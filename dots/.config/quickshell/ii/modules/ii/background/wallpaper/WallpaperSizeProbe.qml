import QtQuick
import Quickshell.Io

Process {
    id: probe
    property string path
    
    signal sizeDetected(int width, int height)
    
    readonly property string lowerPath: String(path ?? "").toLowerCase()
    readonly property bool isVideo: lowerPath.endsWith(".mp4") || lowerPath.endsWith(".webm") || lowerPath.endsWith(".mkv") || lowerPath.endsWith(".avi") || lowerPath.endsWith(".mov") || lowerPath.endsWith(".m4v") || lowerPath.endsWith(".ogv")
    readonly property bool isAvif: lowerPath.endsWith(".avif")
    // -ping reads the header only. Without it identify decodes the whole picture
    // (0.3 s for a 24 MP JPEG, ~1 s at login with one probe per screen), and the
    // wallpaper plane waits for this answer before it can decode at all.
    // ImageMagick builds without libheif/AVIF delegates fail on .avif, so probe
    // those (and any format identify cannot decode) with ffprobe instead.
    command: isVideo
        ? ["sh", "-c", 'magick identify -format "%w %h" "$1[0]" 2>/dev/null || ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of default=noprint_wrappers=1:nokey=1 "$1" 2>/dev/null', "_", path]
        : (isAvif
            ? ["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height", "-of", "default=noprint_wrappers=1:nokey=1", path]
            : ["sh", "-c", 'magick identify -ping -format "%w %h" "$1" 2>/dev/null || ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of default=noprint_wrappers=1:nokey=1 "$1" 2>/dev/null', "_", path])

    stdout: StdioCollector {
        id: collector
        onStreamFinished: {
            const output = collector.text.trim();
            if (!output) return;
            const parts = output.split(/\s+/);
            if (parts.length >= 2) {
                const w = Number(parts[0]);
                const h = Number(parts[1]);
                if (!isNaN(w) && !isNaN(h) && w > 0 && h > 0) {
                    probe.sizeDetected(w, h);
                }
            }
        }
    }
}
