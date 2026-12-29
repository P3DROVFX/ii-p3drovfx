// Segmented button group: 3 px gaps, outer pill and inner 6-8 px corners.
// Selected item morphs to primary colour and full pill. Supports keyboard Left/Right.
// Items: [{ id, label, symbol, enabled, tooltip }].
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.music

RowLayout {
    id: root

    property var items: []
    property string selectedId: ""
    property real controlHeight: MusicStyle.mixControlHeight
    property real innerRadius: MusicStyle.mixInnerRadius
    property bool equalWidths: false
    property color idleColor: MusicStyle.colSurfaceHigh
    property color idleTextColor: MusicStyle.colOnSurface
    property color selectedColor: MusicStyle.colPrimary
    property color selectedTextColor: MusicStyle.colOnPrimary
    property real fontSize: 13
    property int fontWeight: 650
    property real sidePadding: 12
    property real minItemWidth: controlHeight
    property color idleHoverColor: MusicStyle.colSurfaceHighHover
    property color idleActiveColor: MusicStyle.colSurfaceHighActive

    signal picked(string id)

    spacing: MusicStyle.mixGroupGap
    implicitHeight: root.controlHeight

    function _step(delta) {
        const list = Array.from(root.items || []);
        if (list.length === 0) return;
        let idx = list.findIndex(it => String(it?.id || "") === root.selectedId);
        if (idx < 0) idx = 0;
        for (let i = 0; i < list.length; i++) {
            idx = (idx + delta + list.length) % list.length;
            if (list[idx]?.enabled !== false) {
                root.picked(String(list[idx].id));
                return;
            }
        }
    }

    Keys.onLeftPressed: root._step(-1)
    Keys.onRightPressed: root._step(1)

    Repeater {
        model: root.items
        delegate: RippleButton {
            id: seg
            required property var modelData
            required property int index

            readonly property int totalCount: (root.items || []).length
            readonly property bool isFirst: index === 0
            readonly property bool isLast: index === totalCount - 1
            readonly property bool active: String(modelData?.id || "") === root.selectedId
            readonly property bool isEnabled: modelData?.enabled !== false
            readonly property real outerR: MusicStyle.pill(root.controlHeight)
            readonly property real innerR: root.innerRadius

            Layout.fillWidth: root.equalWidths
            Layout.preferredHeight: root.controlHeight
            implicitHeight: root.controlHeight
            implicitWidth: Math.max(root.minItemWidth, rowContent.implicitWidth + root.sidePadding * 2)
            enabled: seg.isEnabled
            opacity: seg.isEnabled ? 1 : 0.42
            activeFocusOnTab: true

            topLeftRadius: (seg.active || seg.isFirst) ? seg.outerR : seg.innerR
            bottomLeftRadius: (seg.active || seg.isFirst) ? seg.outerR : seg.innerR
            topRightRadius: (seg.active || seg.isLast) ? seg.outerR : seg.innerR
            bottomRightRadius: (seg.active || seg.isLast) ? seg.outerR : seg.innerR

            Behavior on topLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
            Behavior on bottomLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
            Behavior on topRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }
            Behavior on bottomRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic } }

            colBackground: seg.active ? root.selectedColor : root.idleColor
            colBackgroundHover: seg.active ? MusicStyle.colPrimaryHover : root.idleHoverColor
            colRipple: seg.active ? MusicStyle.colPrimaryActive : root.idleActiveColor

            Accessible.name: String(seg.modelData?.label || seg.modelData?.tooltip || seg.modelData?.id || "")
            Accessible.role: Accessible.RadioButton
            Accessible.checked: seg.active

            onClicked: root.picked(String(seg.modelData?.id || ""))

            contentItem: Item {
                Row {
                    id: rowContent
                    anchors.centerIn: parent
                    spacing: 6

                    MusicIcon {
                        visible: Boolean(seg.modelData?.symbol)
                        symbol: String(seg.modelData?.symbol || "")
                        size: root.controlHeight <= 34 ? 17 : 19
                        filled: seg.active ? true : MusicStyle.mixIconFilled
                        color: seg.active ? root.selectedTextColor : root.idleTextColor
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    MusicText {
                        visible: Boolean(seg.modelData?.label)
                        text: String(seg.modelData?.label || "")
                        font.pixelSize: root.fontSize
                        font.weight: root.fontWeight
                        color: seg.active ? root.selectedTextColor : root.idleTextColor
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }

            MusicToolTip {
                visible: seg.hovered && Boolean(seg.modelData?.tooltip)
                text: String(seg.modelData?.tooltip || "")
            }

            MusicFocusRing { target: seg }
        }
    }
}
