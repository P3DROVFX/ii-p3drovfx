import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.music

ColumnLayout {
    id: root

    property string label: ""
    // Field fill. Pages sit on the background, so the highest container reads as a field;
    // sheets and dialogs are that same colour and pass colFieldOnSheet instead.
    property color fill: MusicStyle.colSurfaceHighest
    property string placeholder: ""
    property string text: ""
    property string errorText: ""
    property string leadingSymbol: ""
    property int maxLength: 0
    property bool multiline: false
    property bool readOnly: false

    readonly property bool hasError: root.errorText.length > 0
    readonly property bool fieldFocused: root.multiline ? multiInput.activeFocus : singleInput.activeFocus

    signal accepted()
    signal textEdited(string value)

    spacing: MusicStyle.fieldLabelGap

    function focusField(): void {
        if (root.multiline) multiInput.forceActiveFocus();
        else singleInput.forceActiveFocus();
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root.label.length > 0 || root.maxLength > 0
        spacing: MusicStyle.gapSmall

        MusicText {
            Layout.fillWidth: true
            visible: root.label.length > 0
            text: root.label
            font.family: MusicStyle.fontMain
            font.pixelSize: MusicStyle.textCaptionSize
            font.weight: Font.Bold
            font.letterSpacing: MusicStyle.textCaptionTracking
            color: root.hasError ? MusicStyle.colError : MusicStyle.colSubtext
            elide: Text.ElideRight
        }

        MusicText {
            visible: root.maxLength > 0
            text: root.text.length + " / " + root.maxLength
            font.family: MusicStyle.fontMain
            font.pixelSize: MusicStyle.textCaptionSize
            font.weight: Font.Bold
            font.features: MusicStyle.tabular
            color: root.hasError ? MusicStyle.colError : MusicStyle.colSubtext
        }
    }

    Rectangle {
        id: box
        Layout.fillWidth: true
        implicitHeight: root.multiline ? MusicStyle.fieldMultilineHeight : MusicStyle.fieldHeight
        radius: MusicStyle.radiusSmall
        color: root.fill

        HoverHandler {
            id: fieldHover
            enabled: !root.readOnly
            cursorShape: Qt.IBeamCursor
        }

        Rectangle {
            id: hoverLayer
            objectName: "musicFieldHoverLayer"
            anchors.fill: parent
            radius: box.radius
            color: MusicStyle.colOnSurface
            opacity: (!root.readOnly && fieldHover.hovered) ? 0.06 : 0

            Behavior on opacity {
                enabled: MusicStyle.animate
                NumberAnimation {
                    duration: MusicStyle.motionFast.duration
                    easing.type: MusicStyle.motionFast.type
                    easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                }
            }
        }

        // Anel de foco ou erro (§7.1: foco anel 2 px p afastamento 2; erro anel er)
        Rectangle {
            visible: root.hasError || root.fieldFocused
            anchors.fill: parent
            anchors.margins: -MusicStyle.focusRingOffset
            radius: box.radius + MusicStyle.focusRingOffset
            color: "transparent"
            border.width: MusicStyle.focusRingWidth
            border.color: root.hasError ? MusicStyle.colError : MusicStyle.colPrimary
        }

        RowLayout {
            visible: !root.multiline
            anchors.fill: parent
            anchors.leftMargin: MusicStyle.fieldPadX
            anchors.rightMargin: MusicStyle.fieldPadX
            spacing: MusicStyle.searchGap

            MusicIcon {
                visible: root.leadingSymbol.length > 0
                symbol: root.leadingSymbol
                size: MusicStyle.iconNormal
                color: MusicStyle.colSubtext
            }

            TextInput {
                id: singleInput
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                text: root.text
                readOnly: root.readOnly
                maximumLength: root.maxLength > 0 ? root.maxLength : 32767
                color: MusicStyle.colOnSurface
                selectionColor: MusicStyle.colPrimaryContainer
                selectedTextColor: MusicStyle.colOnPrimaryContainer
                font.family: MusicStyle.fontMain
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: Font.Medium
                clip: true
                onTextEdited: {
                    root.text = text;
                    root.textEdited(text);
                }
                onAccepted: root.accepted()

                MusicText {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    visible: singleInput.text.length === 0 && root.placeholder.length > 0
                    text: root.placeholder
                    font: singleInput.font
                    color: MusicStyle.colSubtext
                    elide: Text.ElideRight
                }
            }
        }

        Flickable {
            visible: root.multiline
            anchors.fill: parent
            anchors.leftMargin: MusicStyle.fieldPadX
            anchors.rightMargin: MusicStyle.fieldPadX
            anchors.topMargin: MusicStyle.fieldPadY
            anchors.bottomMargin: MusicStyle.fieldPadY
            clip: true
            contentWidth: width
            contentHeight: multiInput.contentHeight
            boundsBehavior: Flickable.StopAtBounds

            TextEdit {
                id: multiInput
                width: parent.width
                height: Math.max(parent.height, contentHeight)
                text: root.text
                readOnly: root.readOnly
                wrapMode: TextEdit.Wrap
                color: MusicStyle.colOnSurface
                selectionColor: MusicStyle.colPrimaryContainer
                selectedTextColor: MusicStyle.colOnPrimaryContainer
                font.family: MusicStyle.fontMain
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: Font.Medium
                onTextChanged: {
                    if (root.maxLength > 0 && text.length > root.maxLength) {
                        text = text.slice(0, root.maxLength);
                        cursorPosition = text.length;
                    }
                    if (root.text !== text) {
                        root.text = text;
                        root.textEdited(text);
                    }
                }

                MusicText {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    visible: multiInput.text.length === 0 && root.placeholder.length > 0
                    text: root.placeholder
                    font: multiInput.font
                    color: MusicStyle.colSubtext
                    wrapMode: Text.Wrap
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: root.hasError
        spacing: MusicStyle.fieldLabelGap

        MusicIcon {
            symbol: "error"
            size: MusicStyle.fieldErrorIcon
            color: MusicStyle.colError
        }

        MusicText {
            Layout.fillWidth: true
            text: root.errorText
            font.family: MusicStyle.fontMain
            font.pixelSize: MusicStyle.textSmallSize
            font.weight: Font.Medium
            color: MusicStyle.colError
            wrapMode: Text.Wrap
        }
    }
}
