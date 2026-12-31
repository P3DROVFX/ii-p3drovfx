import qs.modules.common
import qs.modules.common.functions
import qs.services
import Qt5Compat.GraphicalEffects
import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Notifications

MaterialShape { // App icon
    id: root
    property string appIcon: ""
    property string summary: ""
    property var urgency: NotificationUrgency.Normal
    property bool isUrgent: urgency === NotificationUrgency.Critical
    property string image: ""
    property real materialIconScale: 0.57
    property real appIconScale: 0.8
    property real smallAppIconScale: 0.49
    property real materialIconSize: implicitSize * materialIconScale
    property real appIconSize: implicitSize * appIconScale
    property real smallAppIconSize: implicitSize * smallAppIconScale
    // `notify-send -i <name>` arrives as an image-path hint, which the server turns into
    // image://icon/<name>. Shell senders pass Material Symbol names there, which no icon
    // theme has, so draw those as a glyph instead of the missing-icon checkerboard.
    readonly property string themedImageName: image.startsWith("image://icon/") ? image.slice(13).split("?")[0] : ""
    readonly property bool imageIsGlyph: themedImageName !== "" && Quickshell.iconPath(themedImageName, true) === ""
    // A phone app's icon file lands after its first notification; image://icon would cache
    // image-missing for that path for the shell's life, a file:// URL reloads by revision.
    readonly property bool appIconFromPhone: appIcon.startsWith(`${IiLinkService.iconDir}/`)
    property int appIconRevision: 0
    readonly property string appIconSource: appIconFromPhone
        ? `file://${appIcon}?v=${appIconRevision}`
        : Quickshell.iconPath(appIcon, "image-missing")

    Connections {
        target: IiLinkService
        enabled: root.appIconFromPhone
        function onAppIconReady(pkg, path) {
            if (path === root.appIcon)
                root.appIconRevision++;
        }
    }

    implicitSize: 38 * scale
    property list<var> urgentShapes: [MaterialShape.Shape.VerySunny, MaterialShape.Shape.SoftBurst,]
    shape: isUrgent ? urgentShapes[Math.floor(Math.random() * urgentShapes.length)] : MaterialShape.Shape.Circle

    color: isUrgent ? Appearance.colors.colPrimaryContainer : Appearance.colors.colSecondaryContainer
    Loader {
        id: materialSymbolLoader
        active: (root.appIcon == "" && root.image == "") || root.imageIsGlyph
        anchors.fill: parent
        sourceComponent: MaterialSymbol {
            text: {
                if (root.imageIsGlyph)
                    return /^[a-z0-9_]+$/.test(root.themedImageName) ? root.themedImageName : "person";
                const defaultIcon = NotificationUtils.findSuitableMaterialSymbol("");
                const guessedIcon = NotificationUtils.findSuitableMaterialSymbol(root.summary);
                return (root.urgency == NotificationUrgency.Critical && guessedIcon === defaultIcon) ? "priority_high" : guessedIcon;
            }
            anchors.fill: parent
            color: isUrgent ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSecondaryContainer
            iconSize: root.materialIconSize
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    Loader {
        id: appIconLoader
        active: root.image == "" && root.appIcon != ""
        anchors.centerIn: parent
        sourceComponent: IconImage {
            id: appIconImage
            implicitSize: root.appIconSize
            asynchronous: false
            source: root.appIconSource
        }
    }
    Loader {
        id: notifImageLoader
        active: root.image != "" && !root.imageIsGlyph
        anchors.fill: parent
        sourceComponent: Item {
            anchors.fill: parent
            MaterialSymbol {
                anchors.centerIn: parent
                visible: notifImage.status === Image.Error
                text: "person"
                iconSize: root.materialIconSize
                color: root.isUrgent ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSecondaryContainer
            }
            StyledImage {
                id: notifImage
                anchors.fill: parent
                readonly property int size: parent.width

                source: root.image
                fillMode: Image.PreserveAspectCrop
                // Notification images can be arbitrary screenshots or remote
                // previews. Do not put every transient notification image in
                // Qt's global image cache; sourceSize in StyledImage keeps the
                // decoded surface bounded to this icon as well.
                cache: false
                antialiasing: true
                asynchronous: !Appearance.kdePlatformTheme || !source.toString().startsWith("image://")
                // A photo (a sender's avatar) takes the icon's round shape, not a square.
                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: notifImage.width
                        height: notifImage.height
                        radius: width / 2
                    }
                }
            }
            Loader {
                id: notifImageAppIconLoader
                active: root.appIcon != ""
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                sourceComponent: IconImage {
                    implicitSize: root.smallAppIconSize
                    asynchronous: false
                    source: root.appIconSource
                }
            }
        }
    }
}
