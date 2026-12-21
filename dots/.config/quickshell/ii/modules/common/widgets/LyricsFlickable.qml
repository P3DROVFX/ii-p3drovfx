import Qt5Compat.GraphicalEffects
import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import Quickshell.Services.Mpris

// Shows Genius lyrics in a scrollable, syncable view. Syncing is based on the current position of the track and the total length, so it's not perfect but it's something.

Item {
    id: root

    property var player: MprisController.activePlayer
    property string plainLyricsString: LyricsService.plainLyrics
    property bool hasPlainLyrics: plainLyricsString.trim().length > 0
    property string geniusLyricsString: plainLyricsString
    property var translations: null
    property color translationColor: Appearance.colors.colSubtext

    property bool hasSyncedLines: LyricsService.syncedLines.length > 0
    property real fontPixelSize: Appearance.font.pixelSize.hugeass * 1.2
    property color textColor: Appearance.colors.colOnLayer0
    property real loadingIndicatorSize: 96
    property color indicatorColor: Appearance.colors.colPrimaryContainer
    property color shapeColor: Appearance.colors.colOnPrimaryContainer

    Timer {
        running: root.player?.playbackState == MprisPlaybackState.Playing && hasSyncedLines
        interval: 250
        repeat: true
        onTriggered: root.player.positionChanged()
    }

    MaterialLoadingIndicator {
        anchors.centerIn: parent
        loading: !root.hasPlainLyrics && !hasSyncedLines
        visible: loading
        implicitSize: root.loadingIndicatorSize
        color: root.indicatorColor
        shapeColor: root.shapeColor
    }

    Flickable {
        id: geniusFlickable
        anchors.fill: parent
        
        opacity: !hasSyncedLines && root.hasPlainLyrics ? 1 : 0
        Behavior on opacity {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }
        

        clip: true
        contentHeight: root.translations ? bilingualLyrics.implicitHeight : geniusText.implicitHeight
        interactive: true

        property bool isSyncing: true

        readonly property real rawTargetY: {
            var lines = root.geniusLyricsString.split('\n')
            var totalLines = lines.length
            
            var currentLineIndex = ((root.player?.position ?? 0) / (root.player?.length || 1)) * totalLines
            
            var averageLineHeight = contentHeight / totalLines
            var targetY = (currentLineIndex * averageLineHeight)
            
            return Math.max(0, targetY - (geniusFlickable.height / 2))
        }

        property real userScrollOffset: Persistent.states.background.mediaMode.userScrollOffset
        onUserScrollOffsetChanged: {
            updateScrolling()
        }

        onMovementEnded: {
            Persistent.states.background.mediaMode.userScrollOffset = contentY - rawTargetY
            isSyncing = true 
        }

        onMovementStarted: isSyncing = false

        onContentHeightChanged: updateScrolling()

        onRawTargetYChanged: {
            updateScrolling()
        }

        function updateScrolling() {
            if (isSyncing && !dragging && !flicking) {
                contentY = Math.max(0, Math.min(contentHeight - height, rawTargetY + userScrollOffset))
            }
        }

        Behavior on contentY {
            enabled: geniusFlickable.isSyncing
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }

        layer.enabled: true
            layer.effect: OpacityMask {
                source: geniusFlickable
                maskSource: Rectangle {
                    width: geniusFlickable.width
                    height: geniusFlickable.height
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 0.3; color: "black" }
                        GradientStop { position: 0.7; color: "black" }
                        GradientStop { position: 1.0; color: "transparent" }
                    }
                }
            }


        StyledText {
            id: geniusText
            visible: !root.translations
            width: parent.width
            text: root.geniusLyricsString
            color: root.textColor
            font.pixelSize: root.fontPixelSize
            font.weight: Font.Medium
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignLeft
            verticalAlignment: Text.AlignTop
            lineHeight: 1.6
        }

        Loader {
            id: bilingualLyrics
            width: parent.width
            active: root.translations !== null
            sourceComponent: Column {
                spacing: Appearance.sizes.elevationMargin
                Repeater {
                    model: root.geniusLyricsString.split("\n")
                    delegate: Column {
                        id: verse
                        required property string modelData
                        width: parent.width
                        spacing: Appearance.sizes.elevationMargin / 2

                        StyledText {
                            width: verse.width
                            text: verse.modelData || " "
                            textFormat: Text.PlainText
                            color: root.textColor
                            font.pixelSize: root.fontPixelSize
                            font.weight: Font.Medium
                            wrapMode: Text.Wrap
                        }

                        StyledText {
                            width: verse.width
                            text: root.translations?.[verse.modelData.trim()] ?? ""
                            visible: text.length > 0
                            textFormat: Text.PlainText
                            color: root.translationColor
                            font.pixelSize: Math.round(root.fontPixelSize * 0.72)
                            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { "wght": 600 })
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }
        }

        TouchpadScrollHandler {
            flickable: geniusFlickable
            onScrolled: geniusFlickable.isSyncing = false
        }
    }
}
