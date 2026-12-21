# ii Camera — Phase 0 Inventory

Mapping of existing backend features in `apps/camera/` to their file/line and API before applying the UI redesign.

| Feature | File:Line | API / Behavior |
|---|---|---|
| Camera list | `apps/camera.qml:82-85`, `apps/camera/CameraStore.qml:251-320` | `MediaDevices.videoInputs` (`_qtDevices`) merged with active sysfs `v4l2loopback` devices (`/sys/devices/virtual/video4linux/video*` with non-empty `format`/`buffers`), hiding idle loopbacks and own virtual output. |
| Phone camera detection | `apps/camera/CameraStore.qml:206-214`, `qs -c ii ipc call phoneCamera status`, `qs -c ii ipc call phoneGallery status` | `isLoopbackDevice(dev)` detects `ii tools camera` / `DroidCam` / `scrcpy-loopback`; `CameraPhoneBridge` polls shell IPC (`phoneCamera status` + `phoneGallery status` for `deviceName` / `connected`). |
| Phone lens | Shell `IiCameraService.phoneStatus.lenses` | Not exposed via `phoneCamera` IPC in standalone app (`apps/` must not import shell `services/`). Hidden unless phone lenses are exposed by IPC. |
| Resolution | `apps/camera/CameraStore.qml:375-431, 955-970` | `v4l2-ctl -d <dev> --list-formats-ext` probes `MJPG` and `1920x1080` (`supports1080p`, `supportsMjpg`); `setResolution("720p"\|"1080p")` applies via `v4l2-ctl --set-fmt-video` for physical cameras. |
| Virtual webcam | `apps/camera/CameraStore.qml:433-760` | Sysfs probe of `/sys/devices/virtual/video4linux/video*`; `availableVirtualTargets` filters free non-source loopbacks; `enableVirtualWebcam()`/`disableVirtualWebcam()`/`toggleVirtualWebcam()` launches dual-output `ffmpeg` (`-f v4l2 -pix_fmt yuyv422 <dst>` + local UDP MPEG-TS preview via `MediaPlayer`). |
| Self-timer | `apps/camera/CameraStore.qml:25, 932-939, 980-990` | `countdown` (0 / 3 / 5 / 10 s), `countdownActive`, `countdownRemaining`, `setCountdown(s)`, `cancelCountdown()`. |
| Burst | `apps/camera/CameraStore.qml:27, 882-885, 998-1015` | `burst` bool, `burstActive`, `startBurst()` / `finishBurst()` (extended with `burstCount`: 3 / 5 / 10, default 5). |
| Composition grid | `apps/camera/CameraStore.qml:26, 877-880`, `apps/camera.qml:219-264` | `grid` bool, `toggleGrid()`, Canvas rule-of-thirds overlay (updated to align to video `contentRect`). |
| Mirror | `apps/camera/CameraStore.qml:24, 872-875`, `apps/camera.qml:178-183` | Preview-only horizontal flip (`xScale: mirror ? -1 : 1`); extended to persist per camera with smart default (`true` for built-in/front, `false` otherwise). |
| Zoom | `apps/camera/CameraStore.qml:57, 916-930`, `apps/camera.qml:178-183` | Digital preview zoom (`scale` on preview stage); extended range from 1.0–3.0 to 1.0–4.0 with steps `[1, 1.5, 2, 3, 4]` and wheel ±0.1. |
| Filters | `apps/camera/CameraStore.qml:142-160, 887-914`, `apps/camera.qml:192-202` | `MultiEffect` live shader presets (`none`/`original`, `mono`, `vivid`, `warm`, `cool`, `fade`, `noir`); preview shader grading only (photo fallback via `grabToImage` captures graded preview). |
| Photo / Video capture | `apps/camera/CameraStore.qml:965-1340`, `apps/camera.qml:96-168` | `ImageCapture.captureToFile(path)` with `previewFrame.grabToImage` fallback (and direct fallback in `player` mode) saving to `~/Pictures/Camera`; `MediaRecorder` MP4/H.264+AAC saving to `~/Videos/Camera`. |
| Switch camera | `apps/camera/CameraStore.qml:350-360` | `cycleDevice()` cycles `store.devices`, resets zoom to 1×, loads per-camera mirror/resolution. |
| Captures folder / Last capture | `apps/camera/CameraStore.qml:1098-1120` | `openLastShot()` opens in `apps/gallery.qml`; `openCapturesFolder()` opens `photosDirPath` via `xdg-open`. |
| Persistence | `apps/camera/CameraStore.qml:1345-1410` | JSON file at `${Directories.appsState}/camera.json` via `FileView` + atomic `sh` write, debounced. |
