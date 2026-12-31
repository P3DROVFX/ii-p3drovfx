import QtQuick
import QtQuick.Effects
import Quickshell.Io
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.functions

/**
 * The drawing of a phone (assets/icons/phone) with something on its screen: the phone's own
 * wallpaper when the shell has it, a gradient of the theme otherwise, and whatever the caller
 * puts inside. `screens.json` says where the screen is in each drawing; a picture it does not
 * know is the user's own photo, shown as it is.
 *
 * Give it a height: the width follows the model's. `unit` is a hundredth of that height, for
 * content that has to scale with the phone.
 */
Item {
    id: root

    /// The picture's path or url, as BluetoothDeviceImages.phoneImageFor gives it.
    property string picture: ""
    /// The paired phone's id: its wallpaper is read from `iilink/phonewall/<device>` as it changes.
    property string device: ""
    /// Which of the phone's two pictures: the lock screen's or the home screen's.
    property bool locked: true
    property bool shadow: true
    default property alias screenData: screenContent.data

    readonly property string file: String(root.picture).split("/").pop()
    /// {body, screen, camera} on the drawing's 64-unit grid, or null for the user's own photo.
    readonly property var geometry: root._screens[root.file] ?? null
    readonly property bool hasScreen: root.geometry !== null
    readonly property var _body: root.geometry?.body ?? [0, 0, 64, 64]
    readonly property var _screen: root.geometry?.screen ?? [0, 0, 0, 0, 0]
    readonly property var _camera: root.geometry?.camera ?? []
    readonly property real _px: root.height / root._body[3]
    readonly property real unit: root.height / 100

    property var _screens: ({})
    property var _wall: ({})
    /// The image on the screen now ("" while the phone sent none).
    readonly property string wallpaper: {
        const file = root.locked ? (root._wall.lock || root._wall.home) : root._wall.home;
        if (!file || !root.device)
            return "";
        return "file://" + (String(file).startsWith("/") ? file : `${root._wallDir}/${file}`);
    }
    readonly property string _wallDir: `${FileUtils.trimFileProtocol(Directories.state)}/user/iilink/phonewall/${root.device}`

    implicitHeight: 480
    implicitWidth: root.height * root._body[2] / root._body[3]

    FileView {
        path: `${FileUtils.trimFileProtocol(Directories.assetsPath)}/icons/phone/screens.json`
        watchChanges: false
        printErrors: false
        onLoaded: root._screens = root._parse(text())
    }
    FileView {
        path: root.device ? `${root._wallDir}/index.json` : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root._wall = root._parse(text())
        onLoadFailed: root._wall = ({})
    }
    function _parse(content: string): var {
        try {
            return JSON.parse(content) ?? {};
        } catch (e) {
            return {}; // caught mid-write: the next change brings the whole file
        }
    }

    RectangularShadow {
        visible: root.shadow && root.hasScreen
        anchors.fill: parent
        anchors.margins: 2 * root.unit
        radius: 7 * root.unit
        offset.y: 3.6 * root.unit
        blur: 6 * root.unit
        color: Qt.rgba(0, 0, 0, 0.4)
    }
    Item {
        anchors.fill: parent
        clip: root.hasScreen
        Image {
            x: -root._body[0] * root._px
            y: -root._body[1] * root._px
            width: 64 * root._px
            height: width
            source: root.picture === "" ? "" : String(root.picture).includes("://") ? root.picture : "file://" + root.picture
            sourceSize: Qt.size(512, 512)
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            smooth: true
            mipmap: true
        }
    }

    ClippingRectangle {
        id: glass
        visible: root.hasScreen
        x: (root._screen[0] - root._body[0]) * root._px
        y: (root._screen[1] - root._body[1]) * root._px
        width: root._screen[2] * root._px
        height: root._screen[3] * root._px
        radius: root._screen[4] * root._px
        color: "transparent"
        contentUnderBorder: true

        Rectangle {
            anchors.fill: parent
            visible: picture.status !== Image.Ready
            gradient: Gradient {
                GradientStop { position: 0; color: ColorUtils.mix(Appearance.colors.colPrimaryContainer, Appearance.m3colors.m3shadow, 0.72) }
                GradientStop { position: 0.55; color: ColorUtils.mix(Appearance.colors.colPrimary, Appearance.colors.colPrimaryContainer, 0.45) }
                GradientStop { position: 1; color: ColorUtils.mix(Appearance.colors.colTertiary, Appearance.colors.colPrimaryContainer, 0.6) }
            }
        }
        Image {
            id: picture
            anchors.fill: parent
            source: root.wallpaper
            // Twice the size on screen is enough, whatever the phone sent.
            sourceSize.height: Math.min(1400, Math.ceil(glass.height / 100) * 200)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
        }
        Item {
            id: screenContent
            anchors.fill: parent
        }
        Rectangle { // the front camera, which the picture covered
            visible: root._camera.length === 4
            x: ((root._camera[0] ?? 0) - root._screen[0]) * root._px
            y: ((root._camera[1] ?? 0) - root._screen[1]) * root._px
            width: (root._camera[2] ?? 0) * root._px
            height: (root._camera[3] ?? 0) * root._px
            radius: height / 2
            color: "black"
        }
        Rectangle { // the gesture bar
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 1.3 * root.unit
            width: parent.width * 0.32
            height: 0.9 * root.unit
            radius: height / 2
            color: Qt.rgba(1, 1, 1, 0.85)
        }
    }
}
