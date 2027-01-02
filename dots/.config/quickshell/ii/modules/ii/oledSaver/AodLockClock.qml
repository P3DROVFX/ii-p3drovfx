pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.lock
import "../../common/functions/lock_faces.js" as LockFaces
import "../../common/functions/lock_layout.js" as LockLayout

// The lock's own numerals in outline, and the date, where the lock style has them
// (`lock.layout` clock or cutout). Recorte keeps a small, dark picture of itself.
Item {
    id: root

    readonly property bool cutout: Config.options.lock.layout === "cutout"
    readonly property string face: !GlobalStates.screenLocked && GlobalStates.lockFaceTrial !== ""
        ? GlobalStates.lockFaceTrial : Config.options.lock.clockFace
    readonly property string time: LockFaces.timeDigits(DateTime.clock.date, DateTime.use12HourClock)
    readonly property var metrics: LockLayout.metrics(root.width, root.height)
    readonly property real s: root.metrics.s
    readonly property var shape: LockLayout.cutoutShape(root.width, root.height, root.metrics)
    readonly property var art: LockFaces.art(root.face, root.time, { "thin": true })
    readonly property var place: root.cutout
        ? LockLayout.cutoutClock(root.width, root.height, root.metrics, root.shape, root.face, root.art, false)
        : LockLayout.clock(root.width, root.height, root.metrics, root.face, root.art, { "stand": root.stand })

    // It stays where the lock has it, also beside the wallpaper's subject.
    readonly property var stand: depth.item ? depth.item.standFor(root.face, root.art, root.metrics) : null
    Loader {
        id: depth
        anchors.fill: parent
        active: !root.cutout && Config.options.lock.clockDepth
        sourceComponent: LockPicture {
            screenName: root.screenName
            wantsSubject: true
            mapsOnly: true
        }
    }
    readonly property string screenName: root.Window.window?.screen?.name ?? root.Screen.name

    // Grey with a breath of the theme: few lit subpixels, none at full.
    readonly property real hue: Math.max(0, Appearance.colors.colPrimary.hslHue)
    readonly property color ink: Qt.hsla(root.hue, 0.15, 0.74, 1)
    readonly property color second: Qt.hsla(root.hue, 0.12, 0.58, 1)

    Loader {
        anchors.fill: parent
        active: root.cutout
        sourceComponent: Item {
            LockPicture {
                id: picture
                anchors.fill: parent
                screenName: root.screenName
                wantsPicture: true
            }
            LockCutoutShape {
                anchors.fill: parent
                picture: picture
                shape: root.shape
                size: 0.36
                pops: false
                animated: false
                outline: LockLayout.outline(DateTime.clock.date.getHours(), 0, false)
                ground: "black"
                dim: picture.still ? 0.42 : 0
            }
        }
    }
    LockClockFace {
        x: root.place.x
        y: root.place.y
        face: root.face
        time: root.time
        thin: true
        unit: root.place.unit
        stretch: root.place.stretch > 0 ? root.place.stretch : LockFaces.TALL_REST
        inkHours: root.ink
        inkMinutes: root.cutout || root.face === "trilho" ? root.second : root.ink
    }
    LockGlance {
        x: !root.cutout ? 72 * root.s : root.metrics.tall ? (root.width - width) / 2 : root.place.x + 6 * root.s
        y: !root.cutout ? 52 * root.s : root.place.y + root.place.height + (root.metrics.tall ? 46 : 44) * root.s
        s: root.s
        centred: root.cutout && root.metrics.tall
        dateOnly: true
        ink: Qt.hsla(root.hue, 0.1, 0.67, 1)
    }
}
