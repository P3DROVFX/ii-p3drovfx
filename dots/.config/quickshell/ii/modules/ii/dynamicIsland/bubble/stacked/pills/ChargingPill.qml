import QtQuick
import qs.services
import qs.modules.common.widgets

/** The laptop charging: a bolt and how full it is. */
MarkerPill {
    symbol: "bolt"
    shape: MaterialShape.Shape.Cookie9Sided
    text: Battery.percent + "%"
    tabular: true
}
