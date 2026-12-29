pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle.neural

// A single horizontal clock. The two marks of its colon open in opposite
// directions as the pointer crosses it. No seconds animation or private timer.
Item {
    id: root
    required property bool showBattery
    readonly property var nextAlarm: Config.options.lock.showAlarm ? AlarmService.nextAlarm(DateTime.clock.date) : null
    readonly property bool lifted: hover.hovered && !Appearance.reducedMotion
    readonly property real lean: lifted ? Math.max(-1, Math.min(1, hover.point.position.x * 2 / width - 1)) : 0
    readonly property int mark: Math.round(Math.min(face.height * 0.145, face.width * 0.066))
    Accessible.name: DateTime.time + " · " + DateTime.longDate

    HoverHandler { id: hover }
    Item {
        id: face
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 12, height * 2.72)
        height: Math.min(parent.height - dateRow.height, 232)
        y: (parent.height - height - dateRow.height) / 2

        component Pair: TileLabel {
            width: (face.width - marks.width) / 2
            height: parent.height
            display: true
            weight: 900
            stretch: 112
            font.features: ({ "tnum": 1 })
            font.pixelSize: Math.max(1, Math.round(height * 0.97))
            font.letterSpacing: -Math.round(height * 0.035)
            horizontalAlignment: Text.AlignHCenter
        }
        Pair {
            text: DateTime.hours
        }
        Column {
            id: marks
            anchors.centerIn: parent
            spacing: Math.round(root.mark * 0.36)
            Repeater {
                model: 2
                delegate: MaterialShape {
                    required property int index
                    readonly property int direction: index === 0 ? 1 : -1
                    width: root.mark
                    height: root.mark
                    shape: root.lifted ? MaterialShape.Shape.Flower : MaterialShape.Shape.Cookie6Sided
                    rotation: direction * (root.lifted ? 42 + 42 * root.lean : 0)
                    color: index === 0 ? Appearance.colors.colPrimary : Appearance.colors.colTertiary
                    Behavior on rotation {
                        enabled: !Appearance.reducedMotion
                        animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
                    }
                }
            }
        }
        Pair {
            anchors.right: parent.right
            text: DateTime.minutes
            color: Appearance.colors.colPrimary
        }
    }

    RowLayout {
        id: dateRow
        anchors.horizontalCenter: parent.horizontalCenter
        y: face.y + face.height
        height: root.width >= 470 ? 38 : 30
        width: Math.min(parent.width - 12, implicitWidth)
        spacing: root.width >= 470 ? 14 : 8
        // Use the bar's configured glyph, including its charge ceiling, charging
        // bolt and power profile. No popup or bar action belongs on a locked session.
        Rectangle {
            visible: root.showBattery && Battery.available
            color: ColorUtils.applyAlpha(Appearance.colors.colOnSurface, 0.08)
            radius: Appearance.rounding.full
            Accessible.name: Translation.tr("Battery") + " " + Battery.percent + "%"
            Layout.preferredWidth: Math.ceil(battery.width * battery.scale) + 22
            Layout.preferredHeight: 28
            Loader {
                id: battery
                objectName: "lockBattery"
                anchors.centerIn: parent
                active: parent.visible
                enabled: false
                scale: root.width >= 470 ? 1.2 : 1
                Component.onCompleted: setSource(Qt.resolvedUrl("../bar/widgets/battery/BatteryIndicator.qml"), {
                    disablePopup: true,
                    vertical: false,
                    hoverEnabled: false,
                    colText: Qt.binding(() => Appearance.colors.colOnSurface)
                })
            }
        }
        TileLabel {
            visible: text !== ""
            text: DateTime.meridiem.toUpperCase()
            weight: 760
            color: Appearance.colors.colPrimary
        }
        TileLabel {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: root.width >= 440 ? DateTime.longDate : DateTime.dayNameShort + " · " + DateTime.shortDate
            font.pixelSize: root.width >= 470 ? Appearance.font.pixelSize.larger : Appearance.font.pixelSize.large
            weight: 650
            stretch: 108
            horizontalAlignment: Text.AlignHCenter
        }
        NeuralPill {
            visible: root.nextAlarm !== null
            icon: "alarm"
            label: root.nextAlarm ? Qt.locale().toString(root.nextAlarm.at, Config.options.time.format) : ""
            accented: true
        }
    }
}
