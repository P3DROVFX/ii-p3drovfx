import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.monitor

/// A symbol in a Material shape that morphs when the shape changes. For one or two on a page;
/// lists use the static ShapeBadge. `tone`: secondary | primary | tertiary | container | error | quiet.
MaterialShapeWrappedMaterialSymbol {
    id: root
    property real size: 44
    property string tone: "container"
    implicitSize: root.size
    iconSize: Math.round(root.size * 0.5)
    fill: 1
    shape: MaterialShape.Shape.Cookie9Sided
    color: ({ secondary: MonitorStyle.sc, primary: MonitorStyle.p, tertiary: MonitorStyle.tc, error: MonitorStyle.erc, quiet: MonitorStyle.alpha(MonitorStyle.tx, 0.1) })[root.tone] ?? MonitorStyle.pc
    colSymbol: ({ secondary: MonitorStyle.onsc, primary: MonitorStyle.onp, tertiary: MonitorStyle.ontc, error: MonitorStyle.onerc, quiet: MonitorStyle.tx })[root.tone] ?? MonitorStyle.onpc
}
