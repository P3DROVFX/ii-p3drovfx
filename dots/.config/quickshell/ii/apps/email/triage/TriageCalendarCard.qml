import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

ColumnLayout {
    id: root

    property var card: null
    property bool showDetails: false
    signal actionTriggered(var action, string extraText)

    readonly property var payload: (card && card.payload) ? card.payload : ({})
    readonly property int inviteStartMin: (payload.startMinutes !== undefined && payload.startMinutes >= 0) ? Number(payload.startMinutes) : 900
    readonly property int inviteEndMin: (payload.endMinutes !== undefined && payload.endMinutes > inviteStartMin) ? Number(payload.endMinutes) : (inviteStartMin + 45)
    readonly property var timelineEvents: payload.timelineEvents || []
    readonly property var clashes: payload.clashes || []

    // 7-hour timeline window centered around the invite (clamped to 0..1440)
    readonly property int windowStartHour: Math.max(0, Math.min(17, Math.floor(inviteStartMin / 60) - 2))
    readonly property int windowEndHour: windowStartHour + 7
    readonly property int windowStartMin: windowStartHour * 60
    readonly property int windowSpanMin: (windowEndHour - windowStartHour) * 60

    spacing: 18

    // Header: Date badge + Event title + Time/Duration/Meet + Flower ornament
    RowLayout {
        Layout.fillWidth: true
        spacing: 16

        // Date badge (FRI / 27) — tertiary/primary expressive voice
        Rectangle {
            Layout.preferredWidth: 56
            Layout.preferredHeight: 62
            radius: Appearance.rounding.normal
            color: Appearance.m3colors.m3surfaceContainerHighest
            clip: true

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 20
                    color: Appearance.colors.colTertiary

                    StyledText {
                        anchors.centerIn: parent
                        text: root.payload.dayOfWeek || "DAY"
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        color: Appearance.colors.colOnTertiary
                    }
                }

                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    StyledText {
                        anchors.centerIn: parent
                        text: root.payload.dayOfMonth || "—"
                        font.pixelSize: 22
                        font.weight: Font.Bold
                        color: Appearance.colors.colOnSurface
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 6

            StyledText {
                Layout.fillWidth: true
                text: root.card ? (root.card.title || "") : ""
                font.family: Appearance.font.family.title
                font.pixelSize: Math.round(Appearance.font.pixelSize.huge)
                font.weight: Font.Bold
                color: Appearance.colors.colOnSurface
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }

            Flow {
                Layout.fillWidth: true
                spacing: 10

                StyledText {
                    visible: Boolean(root.payload.startTime)
                    text: (root.payload.startTime || "") + (root.payload.endTime ? (" – " + root.payload.endTime) : "")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.Medium
                    color: Appearance.colors.colOnSurface
                }

                RowLayout {
                    visible: Number(root.payload.durationMinutes || 0) > 0
                    spacing: 4
                    MaterialSymbol {
                        text: "schedule"
                        iconSize: 15
                        color: Appearance.colors.colOnSurfaceVariant
                    }
                    StyledText {
                        text: Number(root.payload.durationMinutes || 0) + " min"
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnSurfaceVariant
                    }
                }

                Rectangle {
                    visible: Boolean(root.payload.meetingLabel)
                    implicitWidth: meetRow.implicitWidth + 14
                    implicitHeight: 24
                    radius: Appearance.rounding.verysmall
                    color: Appearance.colors.colSecondaryContainer

                    RowLayout {
                        id: meetRow
                        anchors.centerIn: parent
                        spacing: 5
                        MaterialSymbol {
                            text: "videocam"
                            iconSize: 14
                            color: Appearance.colors.colOnSecondaryContainer
                        }
                        StyledText {
                            text: root.payload.meetingLabel || ""
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnSecondaryContainer
                        }
                    }
                }
            }
        }

        // Right-side M3E Flower ornament
        Item {
            Layout.preferredWidth: 72
            Layout.preferredHeight: 72
            Layout.alignment: Qt.AlignTop

            MaterialShape {
                anchors.fill: parent
                shape: MaterialShape.Shape.Flower
                color: Appearance.m3colors.m3surfaceContainerHighest

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "calendar_month"
                    iconSize: 30
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }

            Rectangle {
                width: 26
                height: 26
                radius: 13
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                color: Appearance.colors.colPrimary

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "schedule"
                    iconSize: 15
                    color: Appearance.colors.colOnPrimary
                }
            }
        }
    }

    // Mini Day Timeline + Conflict Notice (no borders, surface elevation only)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: timelineCol.implicitHeight + 28
        radius: Appearance.rounding.large
        color: Appearance.m3colors.m3surfaceContainerHigh

        ColumnLayout {
            id: timelineCol
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            // Timeline canvas
            Item {
                id: trackArea
                Layout.fillWidth: true
                Layout.preferredHeight: 92
                clip: true

                // Subtle vertical hour markers (no borders)
                Repeater {
                    model: [0, 2, 4, 6]
                    delegate: Item {
                        required property int modelData
                        readonly property int hr: root.windowStartHour + modelData
                        readonly property real xPos: (modelData / 7.0) * trackArea.width
                        x: xPos
                        y: 0
                        width: 1
                        height: trackArea.height

                        Rectangle {
                            width: 1
                            height: trackArea.height - 18
                            color: Appearance.colors.colOnSurfaceVariant
                            opacity: 0.14
                        }

                        StyledText {
                            x: modelData === 0 ? 4 : -10
                            y: trackArea.height - 16
                            text: (hr < 10 ? "0" : "") + hr
                            font.pixelSize: 11
                            font.family: Appearance.font.family.monospace
                            color: Appearance.colors.colOnSurfaceVariant
                            opacity: 0.8
                        }
                    }
                }

                // Existing calendar events on top lane (surface fill, no borders)
                Repeater {
                    model: root.timelineEvents
                    delegate: Rectangle {
                        required property var modelData
                        readonly property real startFrac: Math.max(0, Math.min(1, (modelData.startMinutes - root.windowStartMin) / root.windowSpanMin))
                        readonly property real endFrac: Math.max(startFrac, Math.min(1, (modelData.endMinutes - root.windowStartMin) / root.windowSpanMin))
                        visible: endFrac > startFrac
                        x: startFrac * trackArea.width
                        y: 4
                        width: Math.max(28, (endFrac - startFrac) * trackArea.width)
                        height: 30
                        radius: Appearance.rounding.verysmall
                        color: Appearance.m3colors.m3surfaceContainerHighest

                        StyledText {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 6
                            verticalAlignment: Text.AlignVCenter
                            text: modelData.title || ""
                            font.pixelSize: 11
                            color: Appearance.colors.colOnSurfaceVariant
                            elide: Text.ElideRight
                        }
                    }
                }

                // Proposed invite block on bottom lane
                Rectangle {
                    id: inviteBlock
                    readonly property real startFrac: Math.max(0, Math.min(1, (root.inviteStartMin - root.windowStartMin) / root.windowSpanMin))
                    readonly property real endFrac: Math.max(startFrac + 0.05, Math.min(1, (root.inviteEndMin - root.windowStartMin) / root.windowSpanMin))
                    x: startFrac * trackArea.width
                    y: 40
                    width: Math.max(36, (endFrac - startFrac) * trackArea.width)
                    height: 30
                    radius: Appearance.rounding.verysmall
                    color: Appearance.colors.colPrimary
                }

                StyledText {
                    x: Math.min(trackArea.width - implicitWidth - 4, inviteBlock.x + inviteBlock.width + 10)
                    y: inviteBlock.y + 6
                    text: root.card ? (root.card.title || "") : ""
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnSurface
                    elide: Text.ElideRight
                    width: Math.max(60, trackArea.width - x - 4)
                }
            }

            // Conflict notice (tertiary voice per M3E guide — error is reserved for failures)
            Rectangle {
                visible: root.clashes.length > 0
                Layout.fillWidth: true
                implicitHeight: clashRow.implicitHeight + 14
                radius: Appearance.rounding.normal
                color: Appearance.colors.colTertiaryContainer

                RowLayout {
                    id: clashRow
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 8

                    MaterialSymbol {
                        text: "event_busy"
                        iconSize: 16
                        color: Appearance.colors.colOnTertiaryContainer
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Clashes with ") + (root.clashes[0] ? root.clashes[0].title : "")
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colOnTertiaryContainer
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }

    // Location details if toggled
    StyledText {
        visible: root.showDetails && Boolean(root.payload.location)
        Layout.fillWidth: true
        text: Translation.tr("Location: ") + (root.payload.location || "")
        font.pixelSize: Appearance.font.pixelSize.small
        color: Appearance.colors.colOnSurfaceVariant
        wrapMode: Text.WordWrap
    }

    // Action buttons
    Flow {
        Layout.fillWidth: true
        spacing: 10

        Repeater {
            model: (root.card && root.card.actions) ? root.card.actions : []
            delegate: TriageActionButton {
                required property var modelData
                label: modelData.label || ""
                iconName: modelData.icon || ""
                style: modelData.style || "outlined"
                onClicked: root.actionTriggered(modelData, "")
            }
        }
    }
}
