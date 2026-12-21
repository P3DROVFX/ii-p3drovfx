import QtQuick
import qs.services
import "functions/devtools.js" as DevToolsEngine

QtObject {
    id: host

    function qrColors(style, colors) {
        if (colors && Object.keys(colors).length > 0)
            return DevToolsEngine.qrSvgResolveColors(style || QrCode.style, colors);
        return QrCode.colors(style);
    }

    function qrSvg(visual, colors, options) {
        if (colors && Object.keys(colors).length > 0) {
            const opts = Object.assign({}, options, { shapes: QrCode._shapesCache });
            return DevToolsEngine.qrSvg(visual, colors, opts);
        }
        return QrCode.svg(visual, options?.style ?? "", options);
    }

    function qrDefaults() {
        return {
            style: QrCode.style,
            decoration: QrCode.decoration
        };
    }

    function runTool(toolId, input, options) {
        return DevToolsEngine.runTool(toolId, input, options);
    }
}
