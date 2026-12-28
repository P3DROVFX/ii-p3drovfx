"""Contracts for the wf-recorder and region-selector integration.

These tests intentionally inspect the command boundary rather than starting a
Wayland capture.  They keep the regression coverage safe for headless CI and
avoid touching the user's active Quickshell session.
"""

from pathlib import Path
import json
import os
import stat
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]
RECORD = (ROOT / "scripts/videos/record.sh").read_text()
CONFIG_QML = (ROOT / "modules/common/Config.qml").read_text()
SCREENSHOT_ACTION = (ROOT / "modules/common/utils/ScreenshotAction.qml").read_text()
REGION_SELECTION = (ROOT / "modules/ii/regionSelector/RegionSelection.qml").read_text()
WAFFLE_REGION_SELECTION = (ROOT / "modules/waffle/screenSnip/WRegionSelectionPanel.qml").read_text()
QUALITY_JS = (ROOT / "modules/common/functions/recordingQuality.js").read_text()
KEYPRESS_MONITOR = (ROOT / "scripts/videos/keypress_monitor.py").read_text()
RECORDER_OVERLAY = (ROOT / "modules/ii/overlay/recorder/RecorderContent.qml").read_text()
RECORDING_TOOLBAR = (ROOT / "modules/ii/recordingToolbar/RecordingToolbarContent.qml").read_text()


class ScreenRecordingContractTests(unittest.TestCase):
    def test_audio_prefers_the_default_sink_monitor(self):
        body = RECORD.split("getaudiooutput() {", 1)[1].split("\n}\ngetactivemonitor", 1)[0]
        self.assertIn("pactl get-default-sink", body)
        self.assertIn('default_monitor="${default_sink}.monitor"', body)
        self.assertIn("pactl list short sources", body)
        self.assertLess(body.index("default_monitor"), body.index("$2 ~ /\\.monitor$/"))

    def test_record_audio_setting_enables_sound_for_every_entry_point(self):
        self.assertIn('jq -r ".screenRecord.recordAudio"', RECORD)
        parse = RECORD.split('MANUAL_REGION=""', 1)[1].split("AUDIO_ARGS=()", 1)[0]
        self.assertIn('if [[ "$REC_RECORD_AUDIO" == "true" ]]; then\n    SOUND_FLAG=1', parse)
        self.assertIn('"${ARGS[i]}" == "--sound"', parse)

    def test_audio_requests_high_bitrate_aac(self):
        block = RECORD.split("AUDIO_ARGS=()", 1)[1].split("\nfi\n", 2)
        self.assertIn('AUDIO_ARGS+=("-C" "aac" "-P" "b=320k")', block[0] + block[1])

    def test_video_is_labelled_limited_range(self):
        # Untagged output is flagged full range and plays back washed out.
        self.assertIn('"-p" "color_range=tv"', RECORD)
        self.assertIn('"-p" "colorspace=$COLOR_MATRIX"', RECORD)

    def test_region_command_has_a_logical_global_geometry_channel(self):
        self.assertIn("recordGeometry = null", SCREENSHOT_ACTION)
        self.assertIn("recordGeometry ? recordGeometry.x : x", SCREENSHOT_ACTION)
        self.assertIn("recordGeometry ? recordGeometry.y : y", SCREENSHOT_ACTION)
        self.assertIn("recordGeometry ? recordGeometry.width : width", SCREENSHOT_ACTION)
        self.assertIn("recordGeometry ? recordGeometry.height : height", SCREENSHOT_ACTION)
        self.assertIn("x: rx + root.monitorOffsetX", REGION_SELECTION)
        self.assertIn("y: ry + root.monitorOffsetY", REGION_SELECTION)
        self.assertIn("x: dragArea.selectionX + root.monitorOffsetX", WAFFLE_REGION_SELECTION)
        self.assertIn("y: dragArea.selectionY + root.monitorOffsetY", WAFFLE_REGION_SELECTION)

    def test_region_recording_does_not_force_the_focused_output(self):
        region_body = RECORD.split("# If a manual region was provided", 1)[1]
        region_body = region_body.split("# Post recording action", 1)[0]
        self.assertNotIn('wf-recorder -o "$(getactivemonitor)"', region_body)

    def test_constant_frame_rate_is_the_only_thing_that_passes_r(self):
        """`-r` *is* wf-recorder's CFR switch, so the variable mode must omit it
        entirely rather than pass a rate nobody honours."""
        body = RECORD.split("CODEC_OPTS=(\"-c\" \"$CODEC\")", 1)[1].split("apply_quality", 1)[0]
        self.assertIn('if [[ "$REC_FRAME_SYNC" != "vfr" ]]; then', body)
        self.assertIn('CODEC_OPTS+=("-r" "$REC_FRAMERATE")', body)
        self.assertNotIn('CODEC_OPTS=("-c" "$CODEC" "-r"', RECORD)

    def test_codecs_are_tested_with_the_recorder_itself(self):
        # A test encode in ffmpeg refused every NVENC card and accepted broken VA-API.
        body = RECORD.split("records_here() {", 1)[1].split("\n}", 1)[0]
        self.assertIn('"$REC_BIN" -y -D -o "$output" "${CODEC_OPTS[@]}"', body)
        self.assertNotIn("testsrc", RECORD)
        candidates = RECORD.split("codec_candidates() {", 1)[1].split("\n}", 1)[0]
        self.assertTrue(candidates.rstrip().endswith('echo "$cpu"'))

    def test_vaapi_scales_with_the_vaapi_scaler(self):
        """VAAPI frames are on the GPU by the time the filter runs; the CPU
        `scale` filter would never see them."""
        body = RECORD.split("apply_quality() {", 1)[1].split("\n}\n", 1)[0]
        self.assertIn('if [[ "$codec" == *_vaapi ]]', body)
        self.assertIn("scale_vaapi=w=${box_w}:h=${box_h}", body)
        self.assertIn("scale=${box_w}:${box_h}", body)
        self.assertIn("force_original_aspect_ratio=decrease", body)
        self.assertIn("force_divisible_by=2", body)
        # A smaller source must be left alone rather than blown up to the box.
        self.assertIn("(( src_w > box_w || src_h > box_h ))", body)

    def test_bitrate_is_derived_and_never_asked_for(self):
        self.assertNotIn("screenRecord.bitrate", RECORD)
        self.assertIn('jq -r ".screenRecord.quality"', RECORD)
        self.assertIn('jq -r ".screenRecord.resolution"', RECORD)
        self.assertIn('jq -r ".screenRecord.frameSync"', RECORD)

    def test_quality_constants_match_between_the_script_and_the_settings_page(self):
        """The settings page shows the bitrate the script will pick, so the two
        copies of the formula have to agree."""
        for name, value in (
            ("QUALITY_BPP_LOW", "0.05"),
            ("QUALITY_BPP_BALANCED", "0.09"),
            ("QUALITY_BPP_HIGH", "0.15"),
            ("BITRATE_FLOOR_MBPS", "1.5"),
            ("BITRATE_CEILING_MBPS", "80"),
        ):
            self.assertIn(f'{name}="{value}"', RECORD, f"{name} missing from record.sh")
            self.assertIn(f"var {name} = {value};", QUALITY_JS, f"{name} missing from recordingQuality.js")

        for preset, box in (
            ("2160p", "3840 2160"),
            ("1440p", "2560 1440"),
            ("1080p", "1920 1080"),
            ("720p", "1280 720"),
            ("480p", "854 480"),
        ):
            self.assertIn(f'{preset}) echo "{box}" ;;', RECORD)
            self.assertIn(f'"{preset}": [{box.replace(" ", ", ")}]', QUALITY_JS)

    def test_keypress_monitor_never_persists_what_it_reads(self):
        """The reader is a keylogger by construction; it may only ever write to
        the pipe the shell holds open."""
        self.assertNotIn("open(", KEYPRESS_MONITOR.replace("os.open(", ""))
        self.assertIn("def emit(", KEYPRESS_MONITOR)
        self.assertIn("print(json.dumps(payload", KEYPRESS_MONITOR)

    def test_keypress_monitor_translates_through_the_active_layout(self):
        """evdev reports physical keys, so a US table would mislabel every
        letter on an AZERTY keyboard."""
        self.assertIn("keymap_new_from_names", KEYPRESS_MONITOR)
        self.assertIn("--layout", KEYPRESS_MONITOR)
        # +8 is the offset between an evdev keycode and an xkb one.
        self.assertIn("code + 8", KEYPRESS_MONITOR)

    def test_recording_does_not_open_the_screenshot_overlay(self):
        snip_body = REGION_SELECTION.split("function snip()", 1)[1]
        overlay_body = snip_body.split("// Trigger screenshot overlay", 1)[1]
        overlay_body = overlay_body.split("root.dismiss();", 1)[0]
        self.assertIn("const isRecording", REGION_SELECTION)
        self.assertIn("if (!isRecording &&", overlay_body)

    def test_mic_flag_and_device_config_are_wired(self):
        self.assertIn('jq -r ".screenRecord.recordMic"', RECORD)
        self.assertIn('jq -r ".screenRecord.micDevice"', RECORD)
        parse = RECORD.split('MANUAL_REGION=""', 1)[1].split("AUDIO_ARGS=()", 1)[0]
        self.assertIn('if [[ "$REC_RECORD_MIC" == "true" ]]; then\n    MIC_FLAG=1', parse)
        self.assertIn('"${ARGS[i]}" == "--mic"', parse)
        mic_fn = RECORD.split("getmicinput() {", 1)[1].split("\n}\n", 1)[0]
        self.assertIn("pactl get-default-source", mic_fn)
        self.assertIn("!= *.monitor", mic_fn)

    def test_desktop_plus_mic_uses_temporary_null_sink_mix_with_cleanup(self):
        self.assertIn('MIX_SINK_NAME="ii_rec_mix"', RECORD)
        self.assertIn('REC_MIX_IDS_FILE="${XDG_RUNTIME_DIR:-/tmp}/ii-record-mix.ids"', RECORD)
        mix_fn = RECORD.split("setup_audio_mix() {", 1)[1].split("\n}\n", 1)[0]
        self.assertIn("module-null-sink", mix_fn)
        self.assertIn("sink_properties=device.description=ii-recording-mix", mix_fn)
        self.assertEqual(mix_fn.count("module-loopback"), 2)
        self.assertIn("latency_msec=20", mix_fn)
        self.assertIn('AUDIO_ARGS=("--audio=${MIX_SINK_NAME}.monitor")', RECORD)
        self.assertIn("trap cleanup EXIT", RECORD)
        self.assertIn("trap on_signal INT TERM", RECORD)
        # Stopping invocation and startup both clean up mix modules
        stop_block = RECORD.split("\nif rec_pid=$(rec_pid); then", 1)[1].split("\nfi\n", 1)[0]
        self.assertIn("unload_mix_modules", stop_block)

    def test_recording_toolbar_passes_mic_independently_of_sound(self):
        toolbar = (ROOT / "modules/ii/recordingToolbar/RecordingToolbar.qml").read_text()
        exec_fn = toolbar.split("function executeRecording()", 1)[1]
        self.assertIn('if (Config.options.screenRecord.recordAudio) args.push("--sound")', exec_fn)
        self.assertIn('if (Config.options.screenRecord.recordMic) args.push("--mic")', exec_fn)
        self.assertNotIn("recordAudio || Config.options.screenRecord.recordMic", exec_fn)

    def test_settings_page_exposes_mic_toggle_and_pipewire_picker(self):
        settings = (ROOT / "modules/settings/configs/widgets/ScreenRecordingConfig.qml").read_text()
        self.assertIn("import Quickshell.Services.Pipewire", settings)
        self.assertIn("PwObjectTracker", settings)
        self.assertIn("Config.options.screenRecord.recordMic", settings)
        self.assertIn("Config.options.screenRecord.micDevice", settings)
        self.assertIn("node.audio && !node.isSink && !node.isStream", settings)

    def test_gsr_config_and_ui_controls_are_wired(self):
        settings = (ROOT / "modules/settings/configs/widgets/ScreenRecordingConfig.qml").read_text()
        self.assertIn("property JsonObject gsr: JsonObject", CONFIG_QML)
        for key in (
            "codec",
            "quality",
            "bitrateMode",
            "cbrBitrateKbps",
            "colorRange",
            "pixelFormat",
            "tune",
            "audioCodec",
            "audioBitrate",
            "mergeAudioTracks",
            "recordCursor",
            "keyint",
            "fallbackCpuEncoding",
            "lowPower",
            "captureSource",
            "restorePortalSession",
        ):
            self.assertIn(f"Config.options.screenRecord.gsr.{key}", settings, f"Missing gsr.{key} in Settings")
            self.assertIn(f"Config.options.screenRecord.gsr.{key}", RECORDER_OVERLAY, f"Missing gsr.{key} in Overlay")

        self.assertIn('"gpu-screen-recorder"', settings)
        self.assertIn('"gpu-screen-recorder"', RECORDER_OVERLAY)
        self.assertIn('"gpu-screen-recorder"', RECORDING_TOOLBAR)
        self.assertIn("gpu-screen-recorder", REGION_SELECTION)

    def test_gsr_signals_and_flatpak_fallback_contracts(self):
        self.assertIn("com.dec05eba.gpu_screen_recorder", RECORD)
        self.assertIn('kill -USR2 "$rec_pid"', RECORD)
        self.assertIn('kill -INT "$rec_pid"', RECORD)
        self.assertIn('comm" == gpu-screen-reco*', RECORD)

    def _run_mocked_gsr(self, config_overrides, cli_args):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            home = tmp_path / "home"
            bin_dir = tmp_path / "bin"
            runtime_dir = tmp_path / "runtime"
            save_dir = tmp_path / "videos"
            args_log = tmp_path / "gsr_args.json"
            for d in (home / ".config/illogical-impulse", home / ".local/state/quickshell", bin_dir, runtime_dir, save_dir):
                d.mkdir(parents=True, exist_ok=True)

            cfg = {
                "screenRecord": {
                    "savePath": str(save_dir),
                    "service": "gpu-screen-recorder",
                    "useGpu": True,
                    "resolution": "native",
                    "framerate": 60,
                    "frameSync": "cfr",
                    "format": "mp4",
                    "recordAudio": False,
                    "recordMic": False,
                    "micDevice": "",
                    "showNotifications": False,
                    "useToolbar": False,
                    "gsr": {
                        "codec": "hevc",
                        "quality": "very_high",
                        "bitrateMode": "auto",
                        "cbrBitrateKbps": 15000,
                        "colorRange": "limited",
                        "pixelFormat": "yuv420",
                        "tune": "performance",
                        "audioCodec": "opus",
                        "audioBitrate": 0,
                        "mergeAudioTracks": True,
                        "recordCursor": True,
                        "keyint": 2.0,
                        "fallbackCpuEncoding": True,
                        "lowPower": False,
                        "captureSource": "auto",
                        "restorePortalSession": True,
                    },
                }
            }
            for k, v in config_overrides.items():
                if k == "gsr":
                    cfg["screenRecord"]["gsr"].update(v)
                else:
                    cfg["screenRecord"][k] = v

            (home / ".config/illogical-impulse/config.json").write_text(json.dumps(cfg))
            (home / ".local/state/quickshell/states.json").write_text(
                json.dumps({"screenRecord": {"active": False, "loading": False, "paused": False, "seconds": 0}})
            )

            def make_stub(name, content):
                p = bin_dir / name
                p.write_text(content)
                p.chmod(p.stat().st_mode | stat.S_IEXEC)

            make_stub(
                "gpu-screen-recorder",
                f"""#!/usr/bin/env python3
import json, sys
with open({str(args_log)!r}, "w") as f:
    json.dump(sys.argv[1:], f)
""",
            )
            make_stub("hyprctl", '#!/usr/bin/env bash\necho \'[{"name":"DP-1","focused":true,"width":2560,"height":1440,"x":0,"y":0,"scale":1.0}]\'\n')
            make_stub("pactl", '#!/usr/bin/env bash\nif [ "$1" = "get-default-sink" ]; then echo "sink0"; elif [ "$1" = "get-default-source" ]; then echo "mic0"; elif [ "$1" = "list" ]; then printf "1\\tsink0.monitor\\n2\\tmic0\\n3\\tusb_mic\\n"; fi\n')
            make_stub("qs", "#!/usr/bin/env bash\nexit 0\n")
            make_stub("notify-send", "#!/usr/bin/env bash\nexit 0\n")

            env = os.environ.copy()
            env["HOME"] = str(home)
            env["XDG_RUNTIME_DIR"] = str(runtime_dir)
            env["XDG_STATE_HOME"] = str(home / ".local/state")
            env["PATH"] = f"{bin_dir}:{env['PATH']}"

            proc = subprocess.run(
                ["bash", str(ROOT / "scripts/videos/record.sh"), "--force-record", *cli_args],
                env=env,
                capture_output=True,
                text=True,
                timeout=15,
            )
            self.assertEqual(proc.returncode, 0, f"record.sh failed: {proc.stderr}")
            return json.loads(args_log.read_text())

    def test_gsr_fullscreen_invocation_passes_all_parameters(self):
        argv = self._run_mocked_gsr(
            {
                "resolution": "1080p",
                "framerate": 120,
                "frameSync": "content",
                "format": "mkv",
                "recordAudio": True,
                "recordMic": True,
                "micDevice": "usb_mic",
                "gsr": {
                    "codec": "av1_10bit",
                    "quality": "ultra",
                    "bitrateMode": "qp",
                    "colorRange": "full",
                    "pixelFormat": "yuv444",
                    "tune": "quality",
                    "audioCodec": "aac",
                    "audioBitrate": 256,
                    "mergeAudioTracks": True,
                    "recordCursor": False,
                    "keyint": 4.0,
                    "fallbackCpuEncoding": False,
                    "lowPower": True,
                },
            },
            ["--fullscreen"],
        )
        pairs = list(zip(argv, argv[1:]))
        self.assertIn(("-w", "DP-1"), pairs)
        self.assertIn(("-c", "mkv"), pairs)
        self.assertIn(("-f", "120"), pairs)
        self.assertIn(("-fm", "content"), pairs)
        self.assertIn(("-s", "1920x1080"), pairs)
        self.assertIn(("-encoder", "gpu"), pairs)
        self.assertIn(("-fallback-cpu-encoding", "no"), pairs)
        self.assertIn(("-k", "av1_10bit"), pairs)
        self.assertIn(("-bm", "qp"), pairs)
        self.assertIn(("-q", "ultra"), pairs)
        self.assertIn(("-cr", "full"), pairs)
        self.assertIn(("-pixfmt", "yuv444"), pairs)
        self.assertIn(("-tune", "quality"), pairs)
        self.assertIn(("-cursor", "no"), pairs)
        self.assertIn(("-keyint", "4.0"), pairs)
        self.assertIn(("-low-power", "yes"), pairs)
        self.assertIn(("-a", "default_output|device:usb_mic"), pairs)
        self.assertIn(("-ac", "aac"), pairs)
        self.assertIn(("-ab", "256"), pairs)

    def test_gsr_region_cbr_and_split_audio_tracks(self):
        argv = self._run_mocked_gsr(
            {
                "format": "gif",  # unsupported by GSR -> falls back to mp4
                "recordAudio": True,
                "recordMic": True,
                "gsr": {
                    "bitrateMode": "cbr",
                    "cbrBitrateKbps": 25000,
                    "mergeAudioTracks": False,
                },
            },
            ["--region", "100,200 800x600"],
        )
        pairs = list(zip(argv, argv[1:]))
        self.assertIn(("-w", "region"), pairs)
        self.assertIn(("-region", "800x600+100+200"), pairs)
        self.assertIn(("-c", "mp4"), pairs)
        self.assertIn(("-bm", "cbr"), pairs)
        self.assertIn(("-q", "25000"), pairs)
        self.assertIn(("-a", "default_output"), pairs)
        self.assertIn(("-a", "default_input"), pairs)

    def test_gsr_portal_capture_source_and_cpu_encoder(self):
        argv = self._run_mocked_gsr(
            {
                "useGpu": False,
                "gsr": {
                    "captureSource": "portal",
                    "restorePortalSession": True,
                },
            },
            ["--fullscreen"],
        )
        pairs = list(zip(argv, argv[1:]))
        self.assertIn(("-w", "portal"), pairs)
        self.assertIn(("-restore-portal-session", "yes"), pairs)
        self.assertIn(("-encoder", "cpu"), pairs)
        self.assertNotIn("-fallback-cpu-encoding", argv)


if __name__ == "__main__":
    unittest.main()
