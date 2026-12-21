#!/usr/bin/env python3
"""One-shot Home Media & Phone helper for the standalone ii File Manager app.

Queries real XDG Pictures (Gallery + Memories), real KDE Connect / iiLink / MTP
phone status and received files, and optional KDE Connect SFTP mounting.
Exits immediately after emitting JSON (0 idle child processes).
"""

from __future__ import annotations

import argparse
import configparser
import json
import os
import subprocess
import time
import urllib.parse
from pathlib import Path

IMG_EXTS = {
    "jpg", "jpeg", "png", "webp", "gif", "bmp", "heic", "heif", "avif", "svg",
    "raw", "cr3", "nef", "arw", "dng", "tiff", "tif",
}
VID_EXTS = {"mp4", "mov", "mkv", "webm", "avi", "m4v", "3gp"}
AUD_EXTS = {"mp3", "flac", "wav", "ogg", "m4a", "opus", "aac"}
ARC_EXTS = {"zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "zst"}
DOC_EXTS = {"docx", "odt", "doc", "rtf"}
COD_EXTS = {"json", "py", "ts", "tsx", "js", "qml", "sh", "yaml", "yml", "toml", "md", "txt"}


def emit(obj: dict, rc: int = 0) -> int:
    sys_stdout = os.fdopen(1, "w", encoding="utf-8", closefd=False)
    sys_stdout.write(json.dumps(obj, ensure_ascii=False, separators=(",", ":")) + "\n")
    sys_stdout.flush()
    return rc


def ext_of(name: str) -> str:
    dot = name.rfind(".")
    if dot <= 0 or dot + 1 >= len(name):
        return ""
    return name[dot + 1 :]


def kind_of(name: str, is_dir: bool) -> str:
    if is_dir:
        return "folder"
    e = ext_of(name).lower()
    if e in IMG_EXTS:
        return "image"
    if e in VID_EXTS:
        return "video"
    if e in AUD_EXTS:
        return "audio"
    if e == "pdf":
        return "pdf"
    if e in DOC_EXTS:
        return "doc"
    if e in ARC_EXTS:
        return "archive"
    if e in COD_EXTS:
        return "code"
    return "text"


def serialize_entry(path: str, name: str, st: os.stat_result, is_dir: bool, is_symlink: bool) -> dict:
    return {
        "path": path,
        "name": name,
        "isDir": is_dir,
        "isSymlink": is_symlink,
        "hidden": name.startswith("."),
        "size": 0 if is_dir else int(st.st_size),
        "mtime": int(st.st_mtime * 1000),
        "kind": kind_of(name, is_dir),
        "ext": "" if is_dir else ext_of(name).upper(),
    }


def xdg_dir(key: str, fallback_rel: str) -> str:
    home = str(Path.home())
    ud = Path(home) / ".config" / "user-dirs.dirs"
    if ud.is_file():
        try:
            for raw in ud.read_text(encoding="utf-8", errors="replace").splitlines():
                line = raw.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                if k.strip() == key:
                    val = v.strip().strip('"').strip("'")
                    val = val.replace("$HOME", home)
                    if val and os.path.isdir(val):
                        return val
        except OSError:
            pass
    fb = os.path.join(home, fallback_rel)
    return fb if os.path.isdir(fb) else home


def scan_pictures(pictures_dir: str) -> tuple[dict, dict]:
    if not pictures_dir or not os.path.isdir(pictures_dir):
        return (
            {"totalImages": 0, "items": []},
            {"hasMemory": False},
        )

    images: list[tuple[float, str, str, os.stat_result]] = []
    videos_by_dir: dict[str, int] = {}
    images_by_dir: dict[str, list[tuple[float, str]]] = {}

    stack: list[tuple[str, int]] = [(pictures_dir, 0)]
    scanned = 0
    max_entries = 1800
    max_depth = 3

    while stack and scanned < max_entries:
        cur_dir, depth = stack.pop()
        try:
            with os.scandir(cur_dir) as it:
                for entry in it:
                    if scanned >= max_entries:
                        break
                    name = entry.name
                    if name.startswith("."):
                        continue
                    scanned += 1
                    try:
                        is_dir = entry.is_dir(follow_symlinks=False)
                        if is_dir:
                            if depth < max_depth:
                                stack.append((entry.path, depth + 1))
                            continue
                        is_sym = entry.is_symlink()
                        st = entry.stat(follow_symlinks=True)
                    except OSError:
                        continue
                    k = kind_of(name, False)
                    if k == "image":
                        images.append((st.st_mtime, entry.path, cur_dir, st))
                        images_by_dir.setdefault(cur_dir, []).append((st.st_mtime, entry.path))
                    elif k == "video":
                        videos_by_dir[cur_dir] = videos_by_dir.get(cur_dir, 0) + 1
                    _ = is_sym
        except OSError:
            continue

    images.sort(key=lambda x: x[0], reverse=True)
    gallery_items = []
    for _mt, p, _par, st in images[:6]:
        gallery_items.append(serialize_entry(p, os.path.basename(p), st, False, False))

    gallery = {
        "totalImages": len(images),
        "items": gallery_items,
    }

    if not images:
        return gallery, {"hasMemory": False}

    now = time.time()
    day = 86400.0
    # Prefer photos ~1 year ago (300..430d), then ~2 years ago (660..800d),
    # else a subfolder album with >= 2 images, else Pictures itself.
    one_yr = [x for x in images if (now - 430 * day) <= x[0] <= (now - 295 * day)]
    two_yr = [x for x in images if (now - 800 * day) <= x[0] <= (now - 660 * day)]

    chosen_dir = ""
    chosen_mtime = images[0][0]
    time_label = ""

    if one_yr:
        chosen_dir = one_yr[0][2]
        chosen_mtime = one_yr[0][0]
        time_label = "One year ago,"
    elif two_yr:
        chosen_dir = two_yr[0][2]
        chosen_mtime = two_yr[0][0]
        time_label = "Two years ago,"
    else:
        sub_albums = [
            (d, lst)
            for d, lst in images_by_dir.items()
            if d != pictures_dir and len(lst) >= 2
        ]
        if sub_albums:
            # Prefer a non-Screenshots album with rich photo count if available
            sub_albums.sort(
                key=lambda kv: (
                    0 if os.path.basename(kv[0]).lower() == "screenshots" else 1,
                    len(kv[1]),
                ),
                reverse=True,
            )
            chosen_dir = sub_albums[0][0]
        else:
            chosen_dir = images[0][2]
        album_imgs = sorted(images_by_dir.get(chosen_dir, []), key=lambda x: x[0], reverse=True)
        if album_imgs:
            chosen_mtime = album_imgs[0][0]
        age_days = max(0.0, (now - chosen_mtime) / day)
        if age_days >= 295:
            time_label = "One year ago,"
        elif age_days >= 45:
            months = max(1, int(round(age_days / 30.0)))
            time_label = f"{months} months ago,"
        else:
            time_label = time.strftime("%B %Y,", time.localtime(chosen_mtime))

    album_imgs = sorted(images_by_dir.get(chosen_dir, []), key=lambda x: x[0], reverse=True)
    if not album_imgs:
        album_imgs = [(images[0][0], images[0][1])]

    cover_path = album_imgs[0][1]
    inset_path = album_imgs[1][1] if len(album_imgs) > 1 else (images[1][1] if len(images) > 1 and images[1][1] != cover_path else "")

    folder_title = os.path.basename(chosen_dir) or "Pictures"
    memory = {
        "hasMemory": True,
        "folderPath": chosen_dir,
        "title": folder_title,
        "timeLabel": time_label,
        "photoCount": len(images_by_dir.get(chosen_dir, [])) or len(album_imgs),
        "videoCount": videos_by_dir.get(chosen_dir, 0),
        "coverPath": cover_path,
        "insetPath": inset_path,
    }
    return gallery, memory


def _kde_share_incoming_dir(dev_id: str, downloads_dir: str) -> str:
    cfg_path = Path.home() / ".config" / "kdeconnect" / dev_id / "kdeconnect_share" / "config"
    if cfg_path.is_file():
        cp = configparser.ConfigParser()
        try:
            cp.read(cfg_path, encoding="utf-8")
            for sec in cp.sections():
                if cp.has_option(sec, "incoming_path"):
                    raw = cp.get(sec, "incoming_path").strip()
                    if raw.startswith("file://"):
                        raw = urllib.parse.unquote(raw[7:])
                    if raw and os.path.isdir(raw):
                        return raw
        except (configparser.Error, OSError):
            pass
    return downloads_dir


def _probe_kdeconnect(downloads_dir: str) -> dict | None:
    try:
        from gi.repository import Gio, GLib
    except ImportError:
        return None

    BUS = "org.kde.kdeconnect"
    DAEMON_PATH = "/modules/kdeconnect"
    DAEMON_IFACE = "org.kde.kdeconnect.daemon"
    DEV_IFACE = "org.kde.kdeconnect.device"
    PROPS_IFACE = "org.freedesktop.DBus.Properties"

    try:
        conn = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        # Check if daemon name has owner (don't autostart if not running)
        dbus_proxy = Gio.DBusProxy.new_sync(
            conn, Gio.DBusProxyFlags.NONE, None,
            "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", None
        )
        has_owner = dbus_proxy.call_sync(
            "NameHasOwner", GLib.Variant("(s)", (BUS,)),
            Gio.DBusCallFlags.NONE, 600, None
        ).get_child_value(0).get_boolean()
        if not has_owner:
            return None

        daemon = Gio.DBusProxy.new_sync(
            conn, Gio.DBusProxyFlags.NONE, None, BUS, DAEMON_PATH, DAEMON_IFACE, None
        )
        # Prefer paired devices (reachable first)
        dev_ids = daemon.call_sync(
            "devices", GLib.Variant("(bb)", (False, True)),
            Gio.DBusCallFlags.NONE, 800, None
        ).get_child_value(0).unpack()
        if not dev_ids:
            return None

        candidates = []
        for raw_id in dev_ids:
            did = str(raw_id)
            dev_path = f"/modules/kdeconnect/devices/{did}"
            props_p = Gio.DBusProxy.new_sync(
                conn, Gio.DBusProxyFlags.NONE, None, BUS, dev_path, PROPS_IFACE, None
            )
            dprops = props_p.call_sync(
                "GetAll", GLib.Variant("(s)", (DEV_IFACE,)),
                Gio.DBusCallFlags.NONE, 600, None
            ).get_child_value(0).unpack()
            reachable = bool(dprops.get("isReachable", False))
            paired = bool(dprops.get("isPaired", False))
            name = str(dprops.get("name", "") or did)
            dtype = str(dprops.get("type", "phone"))
            candidates.append((1 if reachable else 0, 1 if dtype == "phone" else 0, did, name, reachable, paired))

        candidates.sort(key=lambda x: (x[0], x[1]), reverse=True)
        _, _, did, name, reachable, paired = candidates[0]

        battery = -1
        charging = False
        try:
            bat_p = Gio.DBusProxy.new_sync(
                conn, Gio.DBusProxyFlags.NONE, None, BUS, f"/modules/kdeconnect/devices/{did}/battery", PROPS_IFACE, None
            )
            bprops = bat_p.call_sync(
                "GetAll", GLib.Variant("(s)", (f"{DEV_IFACE}.battery",)),
                Gio.DBusCallFlags.NONE, 500, None
            ).get_child_value(0).unpack()
            battery = int(bprops.get("charge", -1))
            charging = bool(bprops.get("isCharging", False))
        except Exception:
            pass

        browse_dir = ""
        can_mount_sftp = False
        try:
            sftp_p = Gio.DBusProxy.new_sync(
                conn, Gio.DBusProxyFlags.NONE, None, BUS, f"/modules/kdeconnect/devices/{did}/sftp", f"{DEV_IFACE}.sftp", None
            )
            can_mount_sftp = True
            mounted = sftp_p.call_sync("isMounted", None, Gio.DBusCallFlags.NONE, 500, None).get_child_value(0).get_boolean()
            if mounted:
                mp = str(sftp_p.call_sync("mountPoint", None, Gio.DBusCallFlags.NONE, 500, None).get_child_value(0).get_string() or "")
                if mp and os.path.isdir(mp):
                    browse_dir = mp
        except Exception:
            pass

        return {
            "source": "kdeconnect",
            "deviceId": did,
            "deviceName": name,
            "paired": paired,
            "reachable": reachable,
            "battery": battery,
            "charging": charging,
            "wifi": reachable,
            "browseDir": browse_dir,
            "canMountSftp": can_mount_sftp,
            "shareDir": _kde_share_incoming_dir(did, downloads_dir),
        }
    except Exception:
        return None


def _ipc_call(target: str, method: str, *extra_args: str, timeout: float = 1.4) -> str:
    try:
        r = subprocess.run(
            ["qs", "-c", "ii", "ipc", "call", target, method, *extra_args],
            capture_output=True, text=True, timeout=timeout,
        )
        if r.returncode == 0:
            return (r.stdout or "").strip()
    except (OSError, subprocess.TimeoutExpired):
        pass
    return ""


def _ipc_json(target: str, method: str, *extra_args: str, timeout: float = 1.4) -> dict | None:
    raw = _ipc_call(target, method, *extra_args, timeout=timeout)
    if not raw or not raw.startswith("{"):
        return None
    try:
        data = json.loads(raw)
        return data if isinstance(data, dict) else None
    except ValueError:
        return None


def _probe_iilink_disk() -> dict | None:
    peers_file = Path.home() / ".local" / "state" / "quickshell" / "user" / "iilink" / "peers.json"
    if not peers_file.is_file():
        return None
    try:
        data = json.loads(peers_file.read_text(encoding="utf-8", errors="replace"))
        if not isinstance(data, list) or not data:
            return None
        data.sort(key=lambda p: int(p.get("lastSeen", 0) or 0), reverse=True)
        top = data[0]
        name = str(top.get("name") or top.get("model") or "").strip()
        if not name:
            return None
        return {
            "source": "iilink",
            "deviceId": str(top.get("id", "")),
            "deviceName": name,
            "model": str(top.get("model", "")),
            "lastSeen": int(top.get("lastSeen", 0) or 0),
        }
    except (OSError, ValueError, TypeError):
        return None


def _probe_gvfs_mtp() -> str:
    gvfs_dir = f"/run/user/{os.getuid()}/gvfs"
    if not os.path.isdir(gvfs_dir):
        return ""
    try:
        with os.scandir(gvfs_dir) as it:
            for entry in it:
                if entry.name.startswith(("mtp:", "gphoto2:")) and entry.is_dir():
                    return entry.path
    except OSError:
        pass
    return ""


def probe_phone(pictures_dir: str, downloads_dir: str) -> dict:
    ii_live = _ipc_json("iiLink", "status")
    pg_live = _ipc_json("phoneGallery", "status")

    kde = _probe_kdeconnect(downloads_dir)
    iil_disk = _probe_iilink_disk()
    mtp_mount = _probe_gvfs_mtp()

    home = str(Path.home())
    iil_incoming = os.path.join(home, ".local", "state", "quickshell", "user", "iilink", "incoming")
    dl_received = os.path.join(downloads_dir, "Received")
    pic_phone = os.path.join(pictures_dir, "Phone")
    pic_phone_ss = os.path.join(pictures_dir, "PhoneScreenshots")
    pic_android = os.path.join(pictures_dir, "AndroidConnect")

    # ── 1. Live iiLink + PhoneGalleryService recents (same source as Dock Shelf) ─
    ii_connected = ii_live.get("connected", []) if ii_live else []
    ii_online = isinstance(ii_connected, list) and len(ii_connected) > 0

    if ii_online or (pg_live and pg_live.get("connected")):
        dev_obj = ii_connected[0] if ii_online else {}
        did = str(dev_obj.get("id") or (pg_live.get("activeDev") if pg_live else "") or "")
        device_name = str(
            dev_obj.get("name")
            or (pg_live.get("deviceName") if pg_live else "")
            or dev_obj.get("model")
            or "Phone"
        )
        pstat = (ii_live.get("phoneStatus") or {}) if ii_live else {}
        bat_obj = pstat.get("battery") or {}
        net_obj = pstat.get("net") or {}
        battery = int(bat_obj["level"]) if "level" in bat_obj and bat_obj["level"] is not None else -1
        charging = bool(bat_obj.get("charging", False))
        wifi = str(net_obj.get("type", "")).lower() == "wifi" or ii_online

        pg_ready = bool(pg_live and pg_live.get("setupState") == "ready")
        recents = (pg_live.get("recents") or []) if pg_live else []
        if pg_ready and not recents:
            _ipc_call("phoneGallery", "watchRecents", "true", timeout=1.0)
            for _ in range(3):
                time.sleep(0.22)
                pg_live = _ipc_json("phoneGallery", "status") or pg_live
                recents = (pg_live.get("recents") or []) if pg_live else []
                if recents:
                    break
            if not recents:
                recents = (pg_live.get("items") or [])[:6]

        thumb_dir = str((pg_live or {}).get("thumbDir") or "")
        thumbs_on_disk = {str(x) for x in ((pg_live or {}).get("thumbsOnDisk") or [])}
        mount_dir = str((pg_live or {}).get("mountDir") or "")
        saved_paths = (pg_live or {}).get("savedPaths") or {}
        has_files_cap = bool((pg_live or {}).get("hasFilesCap", False))

        missing_thumbs: list[str] = []
        files: list[dict] = []
        for it in recents[:6]:
            sid = str(it.get("id", ""))
            if not sid:
                continue
            name = str(it.get("name") or f"{sid}.jpg")
            kind = "video" if it.get("kind") == "video" else "image"
            rel_path = str(it.get("path") or "")

            local_path = str(saved_paths.get(sid) or "")
            if not local_path and os.path.isdir(pic_phone):
                cand_saved = os.path.join(pic_phone, name)
                if os.path.isfile(cand_saved):
                    local_path = cand_saved
            if not local_path and mount_dir and rel_path:
                cand_mnt = os.path.join(mount_dir, rel_path.lstrip("/"))
                if os.path.exists(cand_mnt):
                    local_path = cand_mnt

            thumb_path = ""
            if thumb_dir:
                cand_th = os.path.join(thumb_dir, f"{sid}.jpg")
                if sid in thumbs_on_disk or os.path.isfile(cand_th):
                    thumb_path = cand_th
                else:
                    missing_thumbs.append(sid)

            files.append({
                "id": sid,
                "phoneItem": True,
                "path": local_path,
                "remotePath": rel_path,
                "thumbPath": thumb_path,
                "name": name,
                "isDir": False,
                "isSymlink": False,
                "hidden": False,
                "size": int(it.get("size", 0) or 0),
                "mtime": int(it.get("taken", 0) or 0),
                "kind": kind,
                "ext": ext_of(name).upper(),
            })

        if missing_thumbs and pg_ready:
            _ipc_call("phoneGallery", "wantThumbs", json.dumps(missing_thumbs), timeout=1.0)

        received_dir = pic_phone if os.path.isdir(pic_phone) else (
            dl_received if os.path.isdir(dl_received) else (
                iil_incoming if os.path.isdir(iil_incoming) else downloads_dir
            )
        )
        browse_dir = ""
        if mount_dir and os.path.isdir(mount_dir):
            browse_dir = mount_dir
        elif kde and kde.get("browseDir"):
            browse_dir = kde["browseDir"]
        elif mtp_mount:
            browse_dir = mtp_mount

        return {
            "connected": True,
            "paired": True,
            "reachable": True,
            "source": "iilink",
            "deviceId": did,
            "deviceName": device_name,
            "battery": battery,
            "charging": charging,
            "wifi": wifi,
            "receivedDir": received_dir,
            "browseDir": browse_dir,
            "canMountIiFiles": has_files_cap,
            "canMountSftp": bool(kde and kde.get("canMountSftp") and kde.get("reachable")),
            "needsThumbRefresh": len(missing_thumbs) > 0 or (pg_ready and len(files) == 0),
            "files": files,
        }

    # ── 2. Fallback: KDE Connect / offline iiLink peer / GVFS MTP / local dirs ─
    iil = iil_disk
    iil_incoming = os.path.join(home, ".local", "state", "quickshell", "user", "iilink", "incoming")
    dl_received = os.path.join(downloads_dir, "Received")
    pic_phone = os.path.join(pictures_dir, "Phone")
    pic_phone_ss = os.path.join(pictures_dir, "PhoneScreenshots")
    pic_android = os.path.join(pictures_dir, "AndroidConnect")

    scan_dirs: list[str] = []
    if kde and kde.get("shareDir") and os.path.abspath(kde["shareDir"]) != os.path.abspath(downloads_dir):
        scan_dirs.append(kde["shareDir"])
    for cand in (iil_incoming, dl_received, pic_phone, pic_phone_ss, pic_android):
        if os.path.isdir(cand) and cand not in scan_dirs:
            scan_dirs.append(cand)

    received_files: list[tuple[float, dict]] = []
    for d in scan_dirs:
        try:
            with os.scandir(d) as it:
                for entry in it:
                    if entry.name.startswith("."):
                        continue
                    try:
                        if entry.is_dir(follow_symlinks=False):
                            continue
                        st = entry.stat(follow_symlinks=True)
                    except OSError:
                        continue
                    received_files.append((st.st_mtime, serialize_entry(entry.path, entry.name, st, False, entry.is_symlink())))
        except OSError:
            continue

    received_files.sort(key=lambda x: x[0], reverse=True)
    files = [x[1] for x in received_files[:6]]

    # Best folder to open for "Open folder"
    received_dir = ""
    if files:
        received_dir = os.path.dirname(files[0]["path"])
    elif os.path.isdir(dl_received):
        received_dir = dl_received
    elif kde and kde.get("shareDir") and os.path.isdir(kde["shareDir"]):
        received_dir = kde["shareDir"]
    elif os.path.isdir(pic_phone):
        received_dir = pic_phone
    elif os.path.isdir(iil_incoming):
        received_dir = iil_incoming
    else:
        received_dir = downloads_dir

    # Prefer active reachable KDE Connect, then paired KDE Connect + iiLink display name
    connected = bool(kde or iil or mtp_mount)
    paired = bool((kde and kde.get("paired")) or iil)
    reachable = bool((kde and kde.get("reachable")) or mtp_mount)

    device_name = ""
    if kde and kde.get("reachable"):
        device_name = iil["deviceName"] if (iil and iil.get("deviceName")) else kde["deviceName"]
    elif iil:
        device_name = iil["deviceName"]
    elif kde:
        device_name = kde["deviceName"]
    elif mtp_mount:
        device_name = os.path.basename(mtp_mount)

    browse_dir = ""
    if kde and kde.get("browseDir"):
        browse_dir = kde["browseDir"]
    elif mtp_mount:
        browse_dir = mtp_mount

    return {
        "connected": connected,
        "paired": paired,
        "reachable": reachable,
        "source": "kdeconnect" if (kde and kde.get("reachable")) else ("iilink" if iil else ("kdeconnect" if kde else ("mtp" if mtp_mount else "none"))),
        "deviceId": kde["deviceId"] if kde else (iil["deviceId"] if iil else ""),
        "deviceName": device_name,
        "battery": kde["battery"] if kde else -1,
        "charging": kde["charging"] if kde else False,
        "wifi": bool(kde and kde.get("wifi")),
        "receivedDir": received_dir,
        "browseDir": browse_dir,
        "canMountIiFiles": False,
        "canMountSftp": bool(kde and kde.get("canMountSftp") and kde.get("reachable")),
        "needsThumbRefresh": False,
        "files": files,
    }


def mount_kde_sftp(dev_id: str) -> dict:
    if not dev_id:
        return {"ok": False, "error": "Missing device id"}
    try:
        from gi.repository import Gio
        conn = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        sftp_p = Gio.DBusProxy.new_sync(
            conn, Gio.DBusProxyFlags.NONE, None,
            "org.kde.kdeconnect", f"/modules/kdeconnect/devices/{dev_id}/sftp",
            "org.kde.kdeconnect.device.sftp", None,
        )
        ok = sftp_p.call_sync("mountAndWait", None, Gio.DBusCallFlags.NONE, 5000, None).get_child_value(0).get_boolean()
        mp = str(sftp_p.call_sync("mountPoint", None, Gio.DBusCallFlags.NONE, 1000, None).get_child_value(0).get_string() or "")
        if ok and mp and os.path.isdir(mp):
            return {"ok": True, "mountPoint": mp}
        return {"ok": False, "error": "Failed to mount phone storage"}
    except Exception as e:
        return {"ok": False, "error": str(e)}


def mount_iilink_files() -> dict:
    res = _ipc_call("phoneGallery", "mountFiles", timeout=1.5)
    if res and res.startswith("/") and os.path.isdir(res):
        return {"ok": True, "mountPoint": res}
    if res in ("no_phone", "unavailable"):
        return {"ok": False, "error": "Phone files capability is unavailable"}
    if not res:
        r2 = _ipc_call("iiLink", "browseFiles", timeout=1.5)
        return {"ok": r2 == "ok", "mountPoint": "", "openedExternally": r2 == "ok", "error": "" if r2 == "ok" else "Could not mount phone storage"}
    for _ in range(14):
        time.sleep(0.28)
        st = _ipc_json("phoneGallery", "status")
        mp = str((st or {}).get("mountDir") or "")
        if mp and os.path.isdir(mp):
            return {"ok": True, "mountPoint": mp}
    return {"ok": False, "error": "Timed out waiting for phone SFTP mount"}


def save_phone_item(item_id: str) -> dict:
    sid = str(item_id or "").strip()
    if not sid:
        return {"ok": False, "error": "Missing item id"}
    pictures_dir = xdg_dir("XDG_PICTURES_DIR", "Pictures")
    pic_phone = os.path.join(pictures_dir, "Phone")
    prep = _ipc_call("phoneGallery", "prepare", sid, timeout=1.5)
    if prep == "not_found":
        _ipc_call("phoneGallery", "watchRecents", "true", timeout=1.0)
        time.sleep(0.3)
        prep = _ipc_call("phoneGallery", "prepare", sid, timeout=1.5)
    if prep == "pending":
        for _ in range(14):
            time.sleep(0.25)
            st = _ipc_json("phoneGallery", "status") or {}
            fp = (st.get("fullPaths") or {}).get(sid, "")
            if fp and os.path.isfile(fp):
                break
            md = str(st.get("mountDir") or "")
            if md and os.path.isdir(md):
                break
    sv = _ipc_call("phoneGallery", "save", sid, timeout=1.5)
    if sv == "ok":
        for _ in range(6):
            time.sleep(0.15)
            st = _ipc_json("phoneGallery", "status") or {}
            sp = str((st.get("savedPaths") or {}).get(sid) or "")
            if sp and os.path.isfile(sp):
                return {"ok": True, "savedPath": sp, "folderPath": os.path.dirname(sp)}
        return {"ok": True, "savedPath": "", "folderPath": pic_phone if os.path.isdir(pic_phone) else pictures_dir}
    return {"ok": False, "error": "Could not save item from phone"}


def main() -> int:
    ap = argparse.ArgumentParser(add_help=False)
    ap.add_argument("--action", default="load")
    ap.add_argument("--device-id", default="")
    ap.add_argument("--item-id", default="")
    args, _ = ap.parse_known_args()

    if args.action == "mount-sftp":
        return emit(mount_kde_sftp(args.device_id))
    if args.action == "mount-iilink":
        return emit(mount_iilink_files())
    if args.action == "save-phone-item":
        return emit(save_phone_item(args.item_id))
    if args.action == "release-phone":
        _ipc_call("phoneGallery", "watchRecents", "false", timeout=1.0)
        return emit({"ok": True})

    pictures_dir = xdg_dir("XDG_PICTURES_DIR", "Pictures")
    downloads_dir = xdg_dir("XDG_DOWNLOAD_DIR", "Downloads")
    phone = probe_phone(pictures_dir, downloads_dir)
    if args.action == "phone-only":
        return emit({"ok": True, "phone": phone})

    gallery, memory = scan_pictures(pictures_dir)
    return emit({
        "ok": True,
        "picturesDir": pictures_dir,
        "gallery": gallery,
        "memory": memory,
        "phone": phone,
    })


if __name__ == "__main__":
    raise SystemExit(main())
