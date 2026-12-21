pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common.functions
import qs.modules.common
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Renders LaTeX snippets with MicroTeX.
 * For every request:
 *   1. Hash expression + foreground color + font size + padding
 *   2. Return cached SVG path immediately if already rendered
 *   3. Otherwise run MicroTeX headlessly and emit `renderFinished` (or `renderFailed`)
 */
Singleton {
    id: root

    readonly property int renderPadding: 4 // Prevents glyph cutoff in rendered SVGs

    property list<string> processedHashes: []
    property var processedExpressions: ({})
    property var renderedImagePaths: ({})
    property var failedHashes: ({})
    property string microtexBinaryDir: "/opt/MicroTeX"
    property string microtexBinaryName: "LaTeX"
    property string latexOutputPath: Directories.latexOutput

    signal renderFinished(string hash, string imagePath)
    signal renderFailed(string hash, string error)

    /**
     * Requests rendering of a LaTeX expression.
     * Optional `options`: `{ textSize, foreground, padding, display }`.
     * Returns `[hash, isNew]`.
     */
    function requestRender(expression, options) {
        const expr = String(expression ?? "").trim();
        if (expr.length === 0)
            return ["", false];

        const opts = options ?? ({});
        const textSize = Math.max(8, Math.round(Number(opts.textSize ?? Appearance.font.pixelSize.normal)));
        const foreground = String(opts.foreground ?? Appearance.colors.colOnLayer1);
        const padding = Math.max(0, Math.round(Number(opts.padding ?? root.renderPadding)));
        const displayMode = opts.display !== false;

        const hash = Qt.md5(`${expr}|${foreground}|${textSize}|${padding}|${displayMode ? 1 : 0}|v2`);
        const imagePath = `${latexOutputPath}/${hash}.svg`;

        if (renderedImagePaths[hash]) {
            renderFinished(hash, renderedImagePaths[hash]);
            return [hash, false];
        }
        if (failedHashes[hash]) {
            renderFailed(hash, failedHashes[hash]);
            return [hash, false];
        }
        if (processedHashes.includes(hash)) {
            return [hash, false];
        }

        root.processedHashes.push(hash);
        root.processedExpressions[hash] = expr;

        const renderScript = `
mkdir -p "$(dirname "$4")"
if [ -x "$1/$2" ]; then
    cd "$1" && ./"$2" -headless "-input=$3" "-output=$4" "-textsize=$5" "-padding=$6" "-foreground=$7" -maxwidth=0.85
    exit $?
fi
MJ="\${XDG_DATA_HOME:-$HOME/.local/share}/ii-anki/mathjax/tex2svg.mjs"
if [ -f "$MJ" ] && command -v node >/dev/null 2>&1; then
    TEX="$3" OUT="$4" SIZE="$5" FG="$7" DISP="$8" MJ_SCRIPT="$MJ" node -e '
        const fs = require("fs");
        const { execFileSync } = require("child_process");
        const req = JSON.stringify({ tex: process.env.TEX, display: process.env.DISP === "1" }) + "\\n";
        const raw = execFileSync(process.execPath, [process.env.MJ_SCRIPT], { input: req, encoding: "utf8" }).trim();
        const res = JSON.parse(raw.split("\\n")[0] || "{}");
        if (res.error || !res.svg) {
            process.stderr.write((res.error || "MathJax render failed") + "\\n");
            process.exit(1);
        }
        const exPx = Math.max(6, Number(process.env.SIZE) * 0.52);
        const fg = process.env.FG || "#ffffff";
        let svg = res.svg
            .replace(/currentColor/g, fg)
            .replace(/\\sstyle="[^"]*"/, "")
            .replace(/(width|height)="([0-9.]+)ex"/g, (_, attr, val) => attr + "=\\"" + (parseFloat(val) * exPx).toFixed(2) + "px\\"");
        // QtSvg (SVG Tiny 1.2) drops nested <svg> elements used by MathJax for stretchy
        // delimiters (matrices, cases, underbrace/overbrace, long arrows). Flatten them to <g>.
        const firstEnd = svg.indexOf(">");
        if (firstEnd > 0) {
            const head = svg.slice(0, firstEnd + 1);
            let body = svg.slice(firstEnd + 1, svg.lastIndexOf("</svg>"));
            body = body.replace(/<svg\\b([^>]*)>/g, (_, attrs) => {
                const num = (name, def) => {
                    const m = attrs.match(new RegExp(name + "=\\"([^\\"]+)\\""));
                    return m ? parseFloat(m[1]) : def;
                };
                const x = num("x", 0), y = num("y", 0);
                const w = num("width", 0), h = num("height", 0);
                const vbM = attrs.match(/viewBox="([^"]+)"/);
                let tx = x, ty = y, sx = 1, sy = 1;
                if (vbM) {
                    const p = vbM[1].trim().split(/[\\s,]+/).map(Number);
                    if (p.length === 4 && p[2] > 0 && p[3] > 0) {
                        sx = w > 0 ? w / p[2] : 1;
                        sy = h > 0 ? h / p[3] : 1;
                        tx = x - p[0] * sx;
                        ty = y - p[1] * sy;
                    }
                }
                const tr = (sx !== 1 || sy !== 1)
                    ? "translate(" + tx.toFixed(2) + "," + ty.toFixed(2) + ") scale(" + sx.toFixed(4) + "," + sy.toFixed(4) + ")"
                    : "translate(" + tx.toFixed(2) + "," + ty.toFixed(2) + ")";
                return "<g transform=\\"" + tr + "\\">";
            }).replace(/<\\/svg>/g, "</g>");
            svg = head + body + "</svg>";
        }
        fs.writeFileSync(process.env.OUT, svg, "utf8");
    '
    exit $?
fi
echo "No LaTeX renderer available (install MicroTeX or MathJax via Anki)" >&2
exit 127
`;

        const proc = microtexProcessComponent.createObject(root, {
            renderHash: hash,
            outputPath: imagePath,
            command: [
                "bash", "-c",
                renderScript,
                "--",
                root.microtexBinaryDir,
                root.microtexBinaryName,
                expr,
                imagePath,
                String(textSize),
                String(padding),
                foreground,
                displayMode ? "1" : "0"
            ]
        });
        if (!proc) {
            const err = "Failed to spawn MicroTeX process";
            root.failedHashes[hash] = err;
            root.renderFailed(hash, err);
            return [hash, false];
        }
        return [hash, true];
    }

    Component {
        id: microtexProcessComponent
        Process {
            id: proc
            property string renderHash: ""
            property string outputPath: ""
            property string stderrText: ""
            running: true

            stderr: SplitParser {
                onRead: data => { proc.stderrText += data + "\n"; }
            }

            onExited: (exitCode, exitStatus) => {
                if (exitCode === 0) {
                    root.renderedImagePaths[proc.renderHash] = proc.outputPath;
                    root.renderFinished(proc.renderHash, proc.outputPath);
                } else {
                    const err = proc.stderrText.trim() || `MicroTeX exited with code ${exitCode}`;
                    root.failedHashes[proc.renderHash] = err;
                    root.renderFailed(proc.renderHash, err);
                }
                proc.destroy();
            }
        }
    }
}