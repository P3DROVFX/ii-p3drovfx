import QtQuick
import qs.services
import qs.modules.common.widgets

/** A live notification on the phone: the app, how far it is round the rim, and when it is here. */
MarkerPill {
    id: way

    readonly property var live: (KdeConnectService.shownLives ?? [])[0] ?? null
    readonly property var view: way.live ? KdeConnectService.liveView(way.live) : null
    property double now: Date.now()
    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: way.visible && (way.live?.chrono ?? 0) > 0 && !way.view?.chipValue
        onTriggered: way.now = Date.now()
    }

    picture: way.view?.iconPath ?? ""
    symbol: "electric_moped"
    shape: MaterialShape.Shape.Circle
    text: way.view?.chipValue || KdeConnectService.liveClock(way.live, way.now) || way.view?.status || ""
    tabular: true
    progress: way.view && !way.view.indeterminate ? way.view.progress : -1
}
