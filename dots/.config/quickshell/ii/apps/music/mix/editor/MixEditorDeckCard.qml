pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Left-hand deck identity & tempo card (A uses primaryContainer, B uses tertiaryContainer).
// Outer left corners are 28 px; inner right corners facing the waveform are 8 px.
Rectangle {
    id: root

    required property bool isDeckA
    required property var track
    required property real bpm
    required property string camelot
    required property real speed

    signal bpmClicked()
    signal speedDecremented()
    signal speedIncremented()
    signal speedReset()

    property bool thumbFailed: false
    readonly property string rawCoverInput: String(root.track?.coverUrl || root.track?.thumbnail || "")
    onRawCoverInputChanged: thumbFailed = false
    readonly property string rawUrl: MusicStyle.normalizeImageUrl(root.rawCoverInput)
    readonly property string resizedUrl: MusicStyle.thumb(root.rawCoverInput, 256)
    readonly property string coverUrl: (root.thumbFailed || !root.resizedUrl) ? root.rawUrl : root.resizedUrl

    readonly property color bgColor: root.isDeckA ? MusicStyle.colPrimaryContainer : MusicStyle.colTertiaryContainer
    readonly property color fgColor: root.isDeckA ? MusicStyle.colOnPrimaryContainer : MusicStyle.colOnTertiaryContainer
    readonly property bool hasCover: root.coverUrl.length > 0 && coverBgImg.status === Image.Ready
    readonly property color chipBg: hasCover ? Qt.rgba(bgColor.r, bgColor.g, bgColor.b, 0.62) : Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.16)
    readonly property color chipHover: hasCover ? Qt.rgba(bgColor.r, bgColor.g, bgColor.b, 0.78) : Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.24)
    readonly property color chipActive: hasCover ? Qt.rgba(bgColor.r, bgColor.g, bgColor.b, 0.88) : Qt.rgba(fgColor.r, fgColor.g, fgColor.b, 0.32)

    implicitWidth: 200
    color: root.bgColor
    topLeftRadius: 28
    bottomLeftRadius: 28
    topRightRadius: MusicStyle.mixInnerRadiusWide
    bottomRightRadius: MusicStyle.mixInnerRadiusWide

    // Blurred album art background filling the whole card, masked in a single MultiEffect pass
    // (no nested FBO layers) to the card's asymmetric rounded corners.
    Image {
        id: coverBgImg
        anchors.fill: parent
        visible: false
        source: root.coverUrl
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        sourceSize: Qt.size(256, 256)
        onStatusChanged: {
            if (status === Image.Error && !root.thumbFailed
                && root.resizedUrl !== root.rawUrl && root.rawUrl.length > 0) {
                root.thumbFailed = true;
            }
        }
    }
    Rectangle {
        id: cardMask
        anchors.fill: parent
        visible: false
        layer.enabled: true
        color: "black"
        topLeftRadius: root.topLeftRadius
        bottomLeftRadius: root.bottomLeftRadius
        topRightRadius: root.topRightRadius
        bottomRightRadius: root.bottomRightRadius
    }
    MultiEffect {
        anchors.fill: parent
        visible: root.hasCover
        source: coverBgImg
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 0.38
        blurMax: 16
        maskEnabled: true
        maskSource: cardMask
    }
    Rectangle {
        anchors.fill: parent
        visible: root.hasCover
        topLeftRadius: root.topLeftRadius
        bottomLeftRadius: root.bottomLeftRadius
        topRightRadius: root.topRightRadius
        bottomRightRadius: root.bottomRightRadius
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(root.bgColor.r, root.bgColor.g, root.bgColor.b, 0.30) }
            GradientStop { position: 0.55; color: Qt.rgba(root.bgColor.r, root.bgColor.g, root.bgColor.b, 0.45) }
            GradientStop { position: 1.0; color: Qt.rgba(root.bgColor.r, root.bgColor.g, root.bgColor.b, 0.60) }
        }
    }

    Item {
        anchors.fill: parent
        anchors.topMargin: 14
        anchors.bottomMargin: 14
        anchors.leftMargin: 16
        anchors.rightMargin: 12

        readonly property real innerH: height
        readonly property real bpmRowY: Math.round((innerH - 40 - 40 - 48) * 0.5 + 48)
        readonly property real speedRowY: innerH - 40

        // Track identity block (y = 0, h = 48) — album art lives behind the card
        ColumnLayout {
            x: 0
            y: 0
            width: parent.width
            height: 48
            spacing: 2

            Item { Layout.fillHeight: true }

            MusicText {
                Layout.fillWidth: true
                text: String(root.track?.title || Translation.tr("Track"))
                font.pixelSize: 17
                font.weight: 750
                lineHeightMode: Text.FixedHeight
                lineHeight: 21
                color: root.fgColor
                elide: Text.ElideRight
            }

            MusicText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: String(root.track?.artistsText || "")
                font.pixelSize: 13
                font.weight: 500
                lineHeightMode: Text.FixedHeight
                lineHeight: 18
                color: root.fgColor
                opacity: 0.88
                elide: Text.ElideRight
            }

            Item { Layout.fillHeight: true }
        }

        // BPM + Camelot key split row (h = 40; y = 67 normal / 89 expanded)
        RowLayout {
            x: 0
            y: parent.bpmRowY
            width: parent.width
            height: MusicStyle.mixControlHeight
            spacing: MusicStyle.mixGroupGap

            RippleButton {
                id: bpmBtn
                Layout.fillWidth: true
                Layout.preferredHeight: MusicStyle.mixControlHeight
                topLeftRadius: 20
                bottomLeftRadius: 20
                topRightRadius: MusicStyle.mixInnerRadiusWide
                bottomRightRadius: MusicStyle.mixInnerRadiusWide
                colBackground: root.chipBg
                colBackgroundHover: root.chipHover
                colRipple: root.chipActive
                Accessible.name: Translation.tr("Edit base BPM")
                onClicked: root.bpmClicked()
                contentItem: Item {
                    anchors.fill: parent
                    MusicText {
                        anchors.centerIn: parent
                        text: Translation.tr("%1 BPM").arg(Math.round(root.bpm))
                        font.pixelSize: 15
                        font.weight: 650
                        color: root.fgColor
                    }
                }
                MusicToolTip { visible: bpmBtn.hovered; text: Translation.tr("Override base BPM") }
                MusicFocusRing { target: bpmBtn }
            }

            Rectangle {
                Layout.preferredWidth: 53
                Layout.preferredHeight: MusicStyle.mixControlHeight
                topLeftRadius: MusicStyle.mixInnerRadiusWide
                bottomLeftRadius: MusicStyle.mixInnerRadiusWide
                topRightRadius: 20
                bottomRightRadius: 20
                color: root.chipBg

                MusicText {
                    anchors.centerIn: parent
                    text: root.camelot.length > 0 ? root.camelot : "—"
                    font.pixelSize: 15
                    font.weight: 700
                    color: root.fgColor
                }
            }
        }

        // Speed stepper row (h = 40; y = 112 normal / 156 expanded)
        RowLayout {
            x: 0
            y: parent.speedRowY
            width: parent.width
            height: MusicStyle.mixControlHeight
            spacing: MusicStyle.mixGroupGap

            RippleButton {
                id: decBtn
                Layout.preferredWidth: MusicStyle.mixControlHeight
                Layout.preferredHeight: MusicStyle.mixControlHeight
                enabled: root.speed > 0.751
                opacity: enabled ? 1.0 : 0.45
                topLeftRadius: 20
                bottomLeftRadius: 20
                topRightRadius: MusicStyle.mixInnerRadiusWide
                bottomRightRadius: MusicStyle.mixInnerRadiusWide
                colBackground: root.chipBg
                colBackgroundHover: root.chipHover
                colRipple: root.chipActive
                Accessible.name: Translation.tr("Decrease speed")
                onClicked: root.speedDecremented()
                contentItem: Item {
                    anchors.fill: parent
                    MusicIcon {
                        anchors.centerIn: parent
                        symbol: "remove"
                        size: 20
                        filled: MusicStyle.mixIconFilled
                        color: root.fgColor
                    }
                }
                MusicToolTip { visible: decBtn.hovered; text: Translation.tr("Decrease speed") }
                MusicFocusRing { target: decBtn }
            }

            RippleButton {
                id: speedValBtn
                Layout.fillWidth: true
                Layout.preferredHeight: MusicStyle.mixControlHeight
                buttonRadius: MusicStyle.mixInnerRadiusWide
                colBackground: root.chipBg
                colBackgroundHover: root.chipHover
                colRipple: root.chipActive
                Accessible.name: Translation.tr("Reset speed to 100%")
                onClicked: root.speedReset()
                contentItem: Item {
                    anchors.fill: parent
                    Row {
                        anchors.centerIn: parent
                        spacing: 5
                        MusicIcon {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: root.width >= 180
                            symbol: "speed"
                            size: 18
                            filled: MusicStyle.mixIconFilled
                            color: root.fgColor
                        }
                        MusicText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Math.round(root.speed * 100) + "%"
                            font.pixelSize: 15
                            font.weight: 700
                            color: root.fgColor
                        }
                    }
                }
                MusicToolTip { visible: speedValBtn.hovered; text: Translation.tr("Reset speed to 100%") }
                MusicFocusRing { target: speedValBtn }
            }

            RippleButton {
                id: incBtn
                Layout.preferredWidth: MusicStyle.mixControlHeight
                Layout.preferredHeight: MusicStyle.mixControlHeight
                enabled: root.speed < 1.299
                opacity: enabled ? 1.0 : 0.45
                topLeftRadius: MusicStyle.mixInnerRadiusWide
                bottomLeftRadius: MusicStyle.mixInnerRadiusWide
                topRightRadius: 20
                bottomRightRadius: 20
                colBackground: root.chipBg
                colBackgroundHover: root.chipHover
                colRipple: root.chipActive
                Accessible.name: Translation.tr("Increase speed")
                onClicked: root.speedIncremented()
                contentItem: Item {
                    anchors.fill: parent
                    MusicIcon {
                        anchors.centerIn: parent
                        symbol: "add"
                        size: 20
                        filled: MusicStyle.mixIconFilled
                        color: root.fgColor
                    }
                }
                MusicToolTip { visible: incBtn.hovered; text: Translation.tr("Increase speed") }
                MusicFocusRing { target: incBtn }
            }
        }
    }
}
