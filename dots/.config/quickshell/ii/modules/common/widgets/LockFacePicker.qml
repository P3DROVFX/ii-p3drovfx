pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import "../functions/lock_faces.js" as LockFaces

/**
 * The lock clock's faces as samples of themselves, at 09:30. Pointing at one tries it on
 * whatever preview is beside it (`GlobalStates.lockFaceTrial`); choosing one saves it.
 *
 * Settings and Edit Mode show the same row, in two sizes.
 */
Row {
    id: root

    property real sampleSize: 112
    property real textSize: Appearance.font.pixelSize.small
    property color colDisc: Appearance.colors.colLayer2
    property color colDiscHover: Appearance.colors.colLayer2Hover

    readonly property string current: LockFaces.isFace(Config.options.lock.clockFace) ? Config.options.lock.clockFace : LockFaces.FACES[0]
    readonly property var names: ({
        "bloco": Translation.tr("Block"),
        "trilho": Translation.tr("Rail"),
        "esticado": Translation.tr("Stretched"),
        "redondo": Translation.tr("Rounded"),
        "serifa": Translation.tr("Serif")
    })
    property string trial: ""
    readonly property string shownName: root.names[root.trial !== "" ? root.trial : root.current]

    onTrialChanged: GlobalStates.lockFaceTrial = root.trial
    onVisibleChanged: if (!root.visible) root.trial = ""
    Component.onDestruction: if (root.trial !== "") GlobalStates.lockFaceTrial = ""

    // The samples shrink together before they would run out of the row.
    readonly property int count: LockFaces.FACES.length
    readonly property real discSize: Math.min(root.sampleSize, Math.floor((root.width - (root.count - 1) * 8) / root.count))
    spacing: Math.min(root.sampleSize * 0.5, (root.width - root.count * root.discSize) / (root.count - 1))

    Repeater {
        model: LockFaces.FACES

        delegate: RippleButton {
            id: option
            required property string modelData
            readonly property bool current: root.current === option.modelData
            readonly property color ink: option.current ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSurface

            width: root.discSize
            height: root.discSize + 8 + label.implicitHeight
            padding: 0
            colBackground: "transparent"
            colBackgroundHover: "transparent"
            rippleEnabled: false
            Accessible.role: Accessible.RadioButton
            Accessible.name: root.names[option.modelData]
            Accessible.checked: option.current
            onHoveredChanged: {
                if (option.hovered)
                    root.trial = option.modelData;
                else if (root.trial === option.modelData)
                    root.trial = "";
            }
            onClicked: Config.options.lock.clockFace = option.modelData

            contentItem: Item {
                Rectangle {
                    id: disc
                    width: root.discSize
                    height: width
                    radius: Math.min(Appearance.rounding.full,
                        width * (option.current ? 0.3 : option.hovered || option.visualFocus ? 0.38 : 0.5))
                    color: option.current ? Appearance.colors.colPrimaryContainer
                        : option.hovered || option.visualFocus ? root.colDiscHover : root.colDisc
                    Behavior on radius {
                        enabled: !Appearance.reducedMotion
                        animation: Appearance.animation.elementMoveSmall.numberAnimation.createObject(this)
                    }
                    Behavior on color {
                        enabled: !Appearance.reducedMotion
                        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                    }

                    LockClockFace {
                        // At this size the joints between digits need more room to read as gaps.
                        readonly property real inset: root.discSize * 0.55
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: (disc.height - art.height * unit) / 2
                        face: option.modelData
                        time: "0930"
                        gap: 46
                        stretch: 3.1
                        animated: false
                        unit: Math.min(inset / art.height, inset * 1.02 / art.width)
                        inkHours: option.ink
                        inkMinutes: option.modelData === "trilho" ? Appearance.colors.colPrimary : option.ink
                        Accessible.ignored: true
                    }
                }
                StyledText {
                    id: label
                    anchors.top: disc.bottom
                    anchors.topMargin: 8
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.names[option.modelData]
                    font.pixelSize: root.textSize
                    font.weight: option.current ? Font.Bold : Font.DemiBold
                    color: option.current ? Appearance.colors.colOnLayer1 : Appearance.colors.colSubtext
                }
            }
        }
    }
}
