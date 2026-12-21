#!/usr/bin/env python3
"""Download or record a Wallpaper Engine wallpaper to ~/Pictures/Wallpapers/.

Usage:
    download_wpe_wallpaper.py <workshop_id> [--dest <path>] [--quality preview|full|record] [--duration 15] [--fps 60]

Quality modes:
  preview  (default): Copies the preview file (fast, low-res for scene wallpapers).
  full:              For scene wallpapers, renders a screenshot at monitor
                     resolution via linux-wallpaperengine. For web/preset,
                     copies all project files recursively.
  record:            Records an animated scene/web wallpaper in high quality
                     with wf-recorder to an .mp4 file. For video wallpapers,
                     copies the original video file directly.

For video wallpapers: copies the .mp4/.webm file directly (always full quality).
For scene wallpapers with --quality full: renders screenshot via linux-wallpaperengine.
For scene wallpapers with --quality preview: copies the preview gif/jpg.
For scene/web wallpapers with --quality record: launches linux-wallpaperengine in a
clean window and records it at high quality using wf-recorder.
For web wallpapers with --quality full: copies all project files recursively.
For preset wallpapers: resolves dependency and downloads the base wallpaper.
"""
import os
import sys
import json
import shutil
import signal
import subprocess
import argparse
import time


def find_workshop_paths():
    roots = [
        "/mnt/01DA34356F1F3C40/SteamLibrary/steamapps/workshop/content/431960",
        os.path.expanduser("~/.local/share/Steam/steamapps/workshop/content/431960"),
        os.path.expanduser("~/.steam/steam/steamapps/workshop/content/431960"),
        os.path.expanduser("~/.steam/root/steamapps/workshop/content/431960"),
    ]
    config_path = os.path.expanduser("~/.config/illogical-impulse/config.json")
    if os.path.exists(config_path):
        try:
            with open(config_path, "r") as f:
                cfg = json.load(f)
                assets_path = cfg.get("background", {}).get("wallpaperEngineAssetsPath", "")
                if assets_path:
                    workshop_path = assets_path.replace("common/wallpaper_engine/assets", "workshop/content/431960")
                    workshop_path = workshop_path.replace("common/wallpaper_engine", "workshop/content/431960")
                    if os.path.exists(workshop_path) and workshop_path not in roots:
                        roots.insert(0, workshop_path)
        except Exception:
            pass
    return [r for r in roots if os.path.exists(r)]


def find_assets_dir():
    config_path = os.path.expanduser("~/.config/illogical-impulse/config.json")
    if os.path.exists(config_path):
        try:
            with open(config_path) as f:
                cfg = json.load(f)
            assets_path = cfg.get("background", {}).get("wallpaperEngineAssetsPath", "")
            if assets_path and os.path.exists(assets_path):
                return assets_path
        except Exception:
            pass
    for wp_root in find_workshop_paths():
        for a, b in [
            ("workshop/content/431960", "common/wallpaper_engine/assets"),
            ("workshop/content/431960", "common/wallpaper_engine"),
        ]:
            candidate = wp_root.replace(a, b)
            if os.path.exists(candidate):
                return candidate
    return None


def get_primary_monitor():
    try:
        result = subprocess.run(["hyprctl", "monitors", "-j"], capture_output=True, text=True, timeout=5)
        monitors = json.loads(result.stdout)
        for m in monitors:
            if m.get("focused"):
                return m["name"]
        if monitors:
            return monitors[0]["name"]
    except Exception:
        return None

def is_wpe_running_for(wp_dir):
    try:
        result = subprocess.run(["pgrep", "-a", "-f", "linux-wallpaperengine"], capture_output=True, text=True, timeout=5)
        for line in result.stdout.splitlines():
            if wp_dir in line:
                return True
        return False
    except Exception:
        return False

def capture_with_grim(monitor, output_path):
    try:
        subprocess.run(["grim", "-o", monitor, output_path], capture_output=True, timeout=15)
        return os.path.exists(output_path) and os.path.getsize(output_path) > 0
    except Exception:
        return False


def find_wallpaper_dir(wp_id):
    for root in find_workshop_paths():
        candidate = os.path.join(root, wp_id)
        if os.path.isdir(candidate) and os.path.exists(os.path.join(candidate, "project.json")):
            return candidate
    return None


def notify(summary, body="", urgency="normal"):
    try:
        cmd = ["notify-send", "-a", "WPE Download", "-u", urgency, summary]
        if body:
            cmd.append(body)
        subprocess.run(cmd, timeout=5)
    except Exception:
        pass


def sanitize_filename(name):
    for ch in ['/', '\\', ':', '*', '?', '"', '<', '>', '|']:
        name = name.replace(ch, '_')
    return name.strip()


def get_monitor_resolution(monitor):
    try:
        result = subprocess.run(["hyprctl", "monitors", "-j"], capture_output=True, text=True, timeout=5)
        for m in json.loads(result.stdout):
            if m.get("name") == monitor:
                return m["width"], m["height"]
        return 1920, 1080
    except Exception:
        return 1920, 1080


def render_scene_screenshot(wp_id, wp_dir, assets_dir, output_path, timeout=30):
    monitor = get_primary_monitor()
    if not monitor:
        return False

    # Method 1: linux-wallpaperengine --screenshot (reads from FBO)
    cmd = [
        "linux-wallpaperengine",
        "--screenshot", output_path,
        "--screenshot-delay", "15",
        "--screen-root", monitor,
        "--silent",
        "--disable-mouse",
        "--disable-parallax",
    ]
    if assets_dir and os.path.exists(assets_dir):
        cmd += ["--assets-dir", assets_dir]
    cmd.append(wp_dir)

    if os.path.exists(output_path):
        os.remove(output_path)

    proc = subprocess.Popen(
        cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True,
    )

    waited = 0.0
    while waited < timeout:
        if os.path.exists(output_path) and os.path.getsize(output_path) > 0:
            time.sleep(0.5)
            proc.terminate()
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
            return True

        poll = proc.poll()
        if poll is not None and poll != 0:
            _, err = proc.communicate(timeout=2)
            print(f"[WPE] --screenshot failed (exit {poll}): {err.strip()}", file=sys.stderr)
            break
        time.sleep(0.3)
        waited += 0.3
    else:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()

    # Method 2: grim capture — WPE already running this wallpaper
    if is_wpe_running_for(wp_dir):
        notify("Using grim", f"Capturing via grim on {monitor}")
        if capture_with_grim(monitor, output_path):
            return True

    # Method 3: launch WPE in full-res window + grim the window region
    mw, mh = get_monitor_resolution(monitor)
    notify("Rendering window", f"Full-res capture at {mw}x{mh}")

    win_args = [
        "linux-wallpaperengine",
        "--window", f"0x0x{mw}x{mh}",
        "--silent",
    ]
    if assets_dir and os.path.exists(assets_dir):
        win_args += ["--assets-dir", assets_dir]
    win_args.append(wp_dir)

    win_proc = subprocess.Popen(
        win_args, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True,
    )

    win_geom = None
    for i in range(40):
        poll = win_proc.poll()
        if poll is not None:
            _, err = win_proc.communicate(timeout=2)
            print(f"[WPE] --window mode crashed (exit {poll}): {err.strip()}", file=sys.stderr)
            break

        time.sleep(0.25)
        try:
            clients = subprocess.run(
                ["hyprctl", "clients", "-j"], capture_output=True, text=True, timeout=3
            )
            for c in json.loads(clients.stdout):
                if "wallpaperengine" in (c.get("title", "") or "").lower():
                    at = c.get("at", [0, 0])
                    size = c.get("size", [0, 0])
                    if at and size and size[0] > 100 and size[1] > 100:
                        win_geom = f"{at[0]},{at[1]} {size[0]}x{size[1]}"
                        break
        except Exception:
            pass
        if win_geom:
            break

    if win_geom:
        time.sleep(3)
        subprocess.run(["grim", "-g", win_geom, output_path], capture_output=True, timeout=15)

    win_proc.terminate()
    try:
        win_proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        win_proc.kill()
        win_proc.wait()

    if os.path.exists(output_path) and os.path.getsize(output_path) > 0:
        return True

    return False


def find_wf_recorder():
    """Return path to ii-wf-recorder if installed, else stock wf-recorder."""
    ii_bin = shutil.which("ii-wf-recorder")
    if ii_bin:
        return ii_bin
    xdg_data = os.environ.get("XDG_DATA_HOME", os.path.expanduser("~/.local/share"))
    local_ii = os.path.join(xdg_data, "ii-wf-recorder", "bin", "ii-wf-recorder")
    if os.path.isfile(local_ii) and os.access(local_ii, os.X_OK):
        return local_ii
    return shutil.which("wf-recorder")


def _find_wpe_window(pid):
    """Locate the Hyprland client opened by linux-wallpaperengine."""
    try:
        res = subprocess.run(
            ["hyprctl", "clients", "-j"], capture_output=True, text=True, timeout=3
        )
        clients = json.loads(res.stdout)
    except Exception:
        return None

    # Prefer exact PID match (wrapper uses exec), fallback to window title
    for c in clients:
        if c.get("pid") == pid:
            size = c.get("size", [0, 0])
            if size and size[0] > 100 and size[1] > 100:
                return c
    for c in clients:
        if "wallpaperengine" in (c.get("title", "") or "").lower():
            size = c.get("size", [0, 0])
            if size and size[0] > 100 and size[1] > 100:
                return c
    return None


def _get_cursor_pos():
    """Return current Hyprland cursor position as (x, y), or None."""
    try:
        res = subprocess.run(["hyprctl", "cursorpos"], capture_output=True, text=True, timeout=3)
        parts = res.stdout.strip().split(",")
        if len(parts) == 2:
            return int(parts[0].strip()), int(parts[1].strip())
    except Exception:
        pass
    return None


def _move_cursor(x, y):
    """Move Hyprland cursor to global coordinates (x, y) (Lua + legacy fallback)."""
    ix, iy = int(x), int(y)
    try:
        res = subprocess.run(
            ["hyprctl", "dispatch", f"hl.dsp.cursor.move({{ x = {ix}, y = {iy} }})"],
            capture_output=True, text=True, timeout=3,
        )
        if res.returncode == 0 and "error:" not in (res.stdout + res.stderr).lower():
            return
    except Exception:
        pass
    try:
        subprocess.run(
            ["hyprctl", "dispatch", "movecursor", f"{ix} {iy}"],
            capture_output=True, timeout=3,
        )
    except Exception:
        pass


def _get_cursor_park_pos(monitor_name):
    """Find a global (x, y) position completely outside the recorded monitor.

    If another monitor is attached, parks the cursor on that monitor so
    wlr-screencopy (which forces overlay_cursor=1 in wf-recorder) never sees it.
    On a single-monitor setup, parks at the extreme bottom-right pixel.
    """
    try:
        res = subprocess.run(["hyprctl", "monitors", "-j"], capture_output=True, text=True, timeout=3)
        monitors = json.loads(res.stdout)
        target = None
        other = None
        for m in monitors:
            if m.get("name") == monitor_name:
                target = m
            elif other is None:
                other = m
        if other:
            ox = int(other.get("x", 0)) + int(other.get("width", 100)) // 2
            oy = int(other.get("y", 0)) + int(other.get("height", 100)) // 2
            return ox, oy
        if target:
            tx = int(target.get("x", 0)) + int(target.get("width", 1920)) - 1
            ty = int(target.get("y", 0)) + int(target.get("height", 1080)) - 1
            return tx, ty
    except Exception:
        pass
    return None


def _get_cursor_invisible():
    """Return current Hyprland cursor:invisible boolean value."""
    try:
        res = subprocess.run(
            ["hyprctl", "getoption", "cursor:invisible", "-j"],
            capture_output=True, text=True, timeout=3,
        )
        data = json.loads(res.stdout)
        return bool(data.get("bool", data.get("int", 0)))
    except Exception:
        return False


def _set_cursor_invisible(invisible):
    """Toggle Hyprland cursor:invisible (Lua eval + legacy keyword fallback)."""
    val = "true" if invisible else "false"
    try:
        res = subprocess.run(
            ["hyprctl", "eval", f"hl.config({{ cursor = {{ invisible = {val} }} }})"],
            capture_output=True, text=True, timeout=3,
        )
        if res.returncode == 0 and "error:" not in (res.stdout + res.stderr).lower():
            return
    except Exception:
        pass
    try:
        subprocess.run(
            ["hyprctl", "keyword", "cursor:invisible", val],
            capture_output=True, timeout=3,
        )
    except Exception:
        pass


def record_wallpaper_video(wp_id, wp_dir, assets_dir, output_path, duration=15, fps=60):
    """Record a scene/web wallpaper in high sharpness using linux-wallpaperengine + wf-recorder.

    Renders the wallpaper natively on the Wayland overlay layer at full monitor
    resolution (avoiding tiling/resize blur), hides the compositor cursor via
    Hyprland's cursor:invisible during capture, and encodes with high-sharpness
    libx264 + Lanczos BT.709 conversion.
    """
    recorder_bin = find_wf_recorder()
    if not recorder_bin:
        notify("Recording failed", "wf-recorder is not installed.", "critical")
        return False

    monitor = get_primary_monitor()
    if not monitor:
        notify("Recording failed", "Could not detect active monitor.", "critical")
        return False

    duration = max(3, int(duration))
    fps = max(15, min(144, int(fps)))

    tmp_output = output_path[:-4] + ".recording.mp4" if output_path.lower().endswith(".mp4") else output_path + ".recording.mp4"
    if os.path.exists(tmp_output):
        try:
            os.remove(tmp_output)
        except OSError:
            pass

    stop_requested = False

    def _handle_stop(signum, frame):
        nonlocal stop_requested
        stop_requested = True

    prev_sigterm = signal.signal(signal.SIGTERM, _handle_stop)
    prev_sigint = signal.signal(signal.SIGINT, _handle_stop)

    # Render directly on the Wayland overlay layer at exact native monitor resolution
    wpe_args = [
        "linux-wallpaperengine",
        "--layer", "overlay",
        "--screen-root", monitor,
        "--fps", str(fps),
        "--silent",
        "--disable-mouse",
        "--disable-parallax",
        "--no-fullscreen-pause",
    ]
    if assets_dir and os.path.exists(assets_dir):
        wpe_args += ["--assets-dir", assets_dir]
    wpe_args.append(wp_dir)

    prev_cursor_invisible = _get_cursor_invisible()
    prev_cursor_pos = _get_cursor_pos()
    park_pos = _get_cursor_park_pos(monitor)
    win_proc = subprocess.Popen(
        wpe_args, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True,
    )
    rec_proc = None

    try:
        # Give shaders/textures time to compile and render cleanly before recording
        warmup_end = time.monotonic() + 2.5
        while time.monotonic() < warmup_end:
            if stop_requested:
                return False
            poll = win_proc.poll()
            if poll is not None:
                _, err = win_proc.communicate(timeout=2)
                print(f"[WPE] overlay mode exited ({poll}): {err.strip()}", file=sys.stderr)
                return False
            time.sleep(0.1)

        # Park cursor off the recorded monitor (wf-recorder requests overlay_cursor=1
        # in wlr-screencopy, which ignores cursor:invisible on Hyprland)
        if park_pos:
            _move_cursor(park_pos[0], park_pos[1])
        if not prev_cursor_invisible:
            _set_cursor_invisible(True)
        time.sleep(0.15)

        # Maximum sharpness wf-recorder settings:
        # - Lanczos + full chroma interpolation + BT.709 matrix (no bilinear RGB->YUV blur)
        # - libx264 CRF 10 with reduced deblocking (-2,-2) and AQ mode 2 for crisp linework
        # - yuv420p for universal hwdec playback in mpvpaper / Qt MediaPlayer
        rec_cmd = [
            recorder_bin,
            "-o", monitor,
            "-c", "libx264",
            "--pixel-format", "yuv420p",
            "-r", str(fps),
            "-F", "scale=flags=lanczos+accurate_rnd+full_chroma_int+full_chroma_inp:out_color_matrix=bt709:out_range=tv,format=yuv420p",
            "-p", "preset=fast",
            "-p", "crf=10",
            "-p", "x264-params=deblock=-2,-2:aq-mode=2:aq-strength=0.8:psy-rd=1.2,0.15",
            "-p", "color_range=tv",
            "-p", "colorspace=bt709",
            "-p", "color_primaries=bt709",
            "-p", "color_trc=bt709",
            "-f", tmp_output,
        ]

        rec_proc = subprocess.Popen(
            rec_cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True,
        )

        # Record for the requested duration (or until early stop / process exit)
        end_time = time.monotonic() + duration
        while time.monotonic() < end_time:
            if stop_requested:
                break
            if rec_proc.poll() is not None:
                break
            if win_proc.poll() is not None:
                break
            time.sleep(0.15)

        # Gracefully stop wf-recorder with SIGINT so it writes the MP4 moov atom
        if rec_proc.poll() is None:
            rec_proc.send_signal(signal.SIGINT)
            try:
                rec_proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                rec_proc.terminate()
                try:
                    rec_proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    rec_proc.kill()
                    rec_proc.wait()

        if os.path.exists(tmp_output) and os.path.getsize(tmp_output) > 0:
            shutil.move(tmp_output, output_path)
            return True

        if rec_proc.stderr:
            err = rec_proc.stderr.read().strip()
            if err:
                print(f"[WPE] wf-recorder error: {err}", file=sys.stderr)
        return False
    finally:
        if not prev_cursor_invisible:
            _set_cursor_invisible(False)
        if prev_cursor_pos:
            _move_cursor(prev_cursor_pos[0], prev_cursor_pos[1])
        signal.signal(signal.SIGTERM, prev_sigterm)
        signal.signal(signal.SIGINT, prev_sigint)
        if rec_proc and rec_proc.poll() is None:
            try:
                rec_proc.send_signal(signal.SIGINT)
                rec_proc.wait(timeout=5)
            except Exception:
                rec_proc.kill()
        if win_proc.poll() is None:
            win_proc.terminate()
            try:
                win_proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                win_proc.kill()
                win_proc.wait()
        if os.path.exists(tmp_output):
            try:
                os.remove(tmp_output)
            except OSError:
                pass


def download_wallpaper(wp_id, dest_dir, quality="preview", duration=15, fps=60):
    wp_dir = find_wallpaper_dir(wp_id)
    if not wp_dir:
        notify("Download failed", f"Wallpaper {wp_id} not found on disk.", "critical")
        return False

    project_json_path = os.path.join(wp_dir, "project.json")
    with open(project_json_path, "r") as f:
        data = json.load(f)

    title = data.get("title", f"Wallpaper_{wp_id}")
    wp_type = data.get("type", "NONE")
    file_ref = data.get("file", "")
    preview = data.get("preview", "")
    dependency = data.get("dependency", "")

    safe_title = sanitize_filename(title)
    os.makedirs(dest_dir, exist_ok=True)

    # If this is a preset/dependency, resolve the base wallpaper
    if wp_type == "NONE" and dependency:
        notify("Resolving dependency...", f"Preset '{title}' depends on {dependency}")
        return download_wallpaper(dependency, dest_dir, quality, duration=duration, fps=fps)

    downloaded_files = []

    # --- Video wallpapers: copy the actual video file ---
    if wp_type.lower() == "video" and file_ref:
        src = os.path.join(wp_dir, file_ref)
        if os.path.exists(src):
            ext = os.path.splitext(file_ref)[1]
            dest = os.path.join(dest_dir, f"{safe_title}{ext}")
            if os.path.exists(dest) and os.path.getsize(dest) == os.path.getsize(src):
                notify("Already downloaded", f"'{title}' is already in your wallpapers folder.")
                return True
            shutil.copy2(src, dest)
            notify("Downloaded!", f"Video saved: {safe_title}{ext}")
            return True
        else:
            notify("Download failed", f"Video file not found: {file_ref}", "critical")
            return False

    # --- High-quality video recording for Scene / Web wallpapers ---
    if quality == "record":
        assets_dir = find_assets_dir()
        video_path = os.path.join(dest_dir, f"{safe_title}.mp4")
        notify("Recording wallpaper...", f"'{title}': recording {duration}s at {fps}fps with wf-recorder")
        if record_wallpaper_video(wp_id, wp_dir, assets_dir, video_path, duration=duration, fps=fps):
            size_mb = os.path.getsize(video_path) / (1024 * 1024)
            notify("Recording saved!", f"{safe_title}.mp4 ({size_mb:.1f} MB)")
            return True
        notify("Recording failed", f"Could not record '{title}'", "critical")
        return False

    # --- Web wallpapers ---
    if wp_type.lower() == "web":
        if quality == "full":
            dest_subdir = os.path.join(dest_dir, safe_title)
            if os.path.exists(dest_subdir):
                shutil.rmtree(dest_subdir)
            shutil.copytree(
                wp_dir, dest_subdir,
                ignore=shutil.ignore_patterns("project.json"),
            )
            notify("Downloaded!", f"Web project saved: {safe_title}")
            return True
        else:
            video_exts = ('.mp4', '.webm', '.avi', '.mov')
            for fname in os.listdir(wp_dir):
                if fname.lower().endswith(video_exts):
                    src = os.path.join(wp_dir, fname)
                    dest = os.path.join(dest_dir, f"{safe_title}_{fname}")
                    if not os.path.exists(dest) or os.path.getsize(dest) != os.path.getsize(src):
                        shutil.copy2(src, dest)
                    downloaded_files.append(dest)
            if downloaded_files:
                notify("Downloaded!", f"Web assets saved: {safe_title} ({len(downloaded_files)} files)")
                return True

    # --- Scene wallpapers ---
    if wp_type.lower() == "scene":
        if quality == "full":
            assets_dir = find_assets_dir()
            screenshot_path = os.path.join(dest_dir, f"{safe_title}.png")

            notify("Rendering scene...", f"'{title}': capturing screenshot via linux-wallpaperengine")
            if render_scene_screenshot(wp_id, wp_dir, assets_dir, screenshot_path):
                size_kb = os.path.getsize(screenshot_path) // 1024
                notify("Downloaded!", f"Scene rendered: {safe_title}.png ({size_kb}KB)")
                return True
            else:
                notify("Screenshot failed", f"Falling back to preview for '{title}'", "normal")

        if preview:
            preview_path = os.path.join(wp_dir, preview)
            if os.path.exists(preview_path):
                ext = os.path.splitext(preview)[1]
                dest = os.path.join(dest_dir, f"{safe_title}{ext}")
                shutil.copy2(preview_path, dest)

                if ext.lower() == '.gif':
                    try:
                        png_dest = os.path.join(dest_dir, f"{safe_title}.png")
                        subprocess.run(
                            ["ffmpeg", "-y", "-i", preview_path, "-vframes", "1", png_dest],
                            capture_output=True, timeout=10,
                        )
                    except Exception:
                        pass

                notify("Downloaded!", f"Preview saved: {safe_title}{ext}")
                return True

    # --- Preset/other with full quality: copy all non-metadata files ---
    if quality == "full":
        extra_files = []
        for fname in os.listdir(wp_dir):
            if fname in ("project.json", "preview.jpg", "preview.gif", "preview.png", "scene.pkg", "gifscene.pkg"):
                continue
            if fname == os.path.basename(file_ref) if file_ref else False:
                continue
            src = os.path.join(wp_dir, fname)
            if os.path.isfile(src):
                dest = os.path.join(dest_dir, f"{safe_title}_{fname}")
                shutil.copy2(src, dest)
                extra_files.append(dest)
            elif os.path.isdir(src):
                dest = os.path.join(dest_dir, f"{safe_title}_{fname}")
                if os.path.exists(dest):
                    shutil.rmtree(dest)
                shutil.copytree(src, dest)
                extra_files.append(dest)
        if extra_files:
            notify("Downloaded!", f"Assets saved: {safe_title} ({len(extra_files)} files)")
            return True

    # If we got here, nothing was downloadable
    notify("Download failed", f"No downloadable content found for '{title}' (type: {wp_type})", "critical")
    return False


def main():
    parser = argparse.ArgumentParser(description="Download or record a WPE wallpaper to ~/Pictures/Wallpapers/")
    parser.add_argument("workshop_id", help="Steam Workshop ID of the wallpaper")
    parser.add_argument("--dest", default=os.path.expanduser("~/Pictures/Wallpapers"),
                        help="Destination directory (default: ~/Pictures/Wallpapers)")
    parser.add_argument("--quality", choices=["preview", "full", "record"], default="preview",
                        help="Quality mode: preview, full (screenshot), or record (wf-recorder MP4)")
    parser.add_argument("--duration", type=int, default=15,
                        help="Recording duration in seconds when --quality record is used (default: 15)")
    parser.add_argument("--fps", type=int, default=60,
                        help="Recording framerate when --quality record is used (default: 60)")
    args = parser.parse_args()

    success = download_wallpaper(
        args.workshop_id, args.dest, args.quality,
        duration=args.duration, fps=args.fps,
    )
    sys.exit(0 if success else 1)


if __name__ == "__main__":
    main()
