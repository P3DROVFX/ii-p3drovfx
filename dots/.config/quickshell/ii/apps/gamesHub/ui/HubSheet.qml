import QtQuick
import qs.services

/**
 * The sheet on the right: a title, some facts, and rows that are gone through with the arrows.
 * What is in it comes from GameSheet, SettingsSheet, PowerSheet or GameMenu.
 */
Rectangle {
    id: root

    property string title: ""
    property var game: null
    property string subtitle: ""
    /// { icon, text, value, on, act, step, close }: `on` makes it a switch, `step` is what left (-1)
    /// and right (1) do, and `close` closes the sheet after it.
    property var rows: []
    property var facts: []
    property int index: 0

    signal closed

    onClosed: HubState.sheet = ""

    // All of it, for who gives it a window of its own.
    implicitHeight: list.y + root.rows.length * (line + list.spacing) + Math.round(20 * HubTheme.u)
    readonly property real line: Math.round(68 * HubTheme.u)

    color: HubTheme.m3surfaceContainerLow
    radius: Math.round(32 * HubTheme.u)

    function act(name: string): bool {
        switch (name) {
        case "up":
            root.index = Math.max(0, root.index - 1);
            break;
        case "down":
            root.index = Math.min(root.rows.length - 1, root.index + 1);
            break;
        case "left":
        case "right": {
            const row = root.rows[root.index], way = name === "left" ? -1 : 1;
            if (row?.step)
                row.step(way);
            else if (row?.on !== undefined && row.on !== (way > 0))
                row.act();
            break;
        }
        case "accept":
            root.press(root.index);
            break;
        case "back":
        case "menu":
            root.closed();
            break;
        }
        list.positionViewAtIndex(root.index, ListView.Contain);
        return true;
    }

    function press(index: int): void {
        const row = root.rows[index];
        root.index = index;
        if (!row)
            return;
        row.act();
        if (row.close)
            root.closed();
    }

    // Under everything, so that a click on the sheet is not one on what is behind it.
    MouseArea {
        anchors.fill: parent
        onWheel: event => event.accepted = true
    }

    Column {
        id: head
        x: Math.round(32 * HubTheme.u)
        y: Math.round(32 * HubTheme.u)
        width: parent.width - 2 * x
        spacing: Math.round(6 * HubTheme.u)

        HubLabel {
            width: parent.width
            text: root.title
            font.pixelSize: Math.round(36 * HubTheme.u)
            font.weight: Font.Bold
            wrapMode: Text.Wrap
            maximumLineCount: 2
        }
        HubLabel {
            visible: text !== ""
            width: parent.width
            text: root.subtitle
            color: HubTheme.m3onSurfaceVariant
        }
    }

    ListView {
        id: list
        anchors {
            top: head.bottom
            topMargin: Math.round(24 * HubTheme.u)
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            bottomMargin: Math.round(20 * HubTheme.u)
            leftMargin: Math.round(20 * HubTheme.u)
            rightMargin: Math.round(20 * HubTheme.u)
        }
        clip: true
        spacing: Math.round(4 * HubTheme.u)
        boundsBehavior: Flickable.StopAtBounds
        model: root.rows.length

        delegate: Rectangle {
            id: line
            required property int index
            readonly property var row: root.rows[index] ?? ({})
            readonly property bool focused: root.index === index
            readonly property color content: focused ? HubTheme.m3onPrimary : HubTheme.m3onSurface

            width: ListView.view.width
            height: root.line
            radius: Math.round(20 * HubTheme.u)
            color: focused ? HubTheme.m3primary : hover.containsMouse ? HubTheme.m3surfaceContainerHigh : "transparent"

            HubIcon {
                id: icon
                x: Math.round(20 * HubTheme.u)
                anchors.verticalCenter: parent.verticalCenter
                text: line.row.icon ?? ""
                filled: line.row.on === true
                color: line.content
                size: 26
            }
            HubLabel {
                anchors {
                    left: icon.right
                    leftMargin: Math.round(18 * HubTheme.u)
                    right: value.left
                    rightMargin: Math.round(12 * HubTheme.u)
                    verticalCenter: parent.verticalCenter
                }
                text: line.row.text ?? ""
                color: line.content
                font.pixelSize: Math.round(20 * HubTheme.u)
                font.weight: Font.Medium
            }
            HubLabel {
                id: value
                anchors {
                    right: parent.right
                    rightMargin: Math.round(20 * HubTheme.u)
                    verticalCenter: parent.verticalCenter
                }
                // The arrows say that left and right do something here.
                text: line.row.on !== undefined ? "" : line.row.step ? `‹  ${line.row.value}  ›` : line.row.value ?? ""
                color: line.content
                opacity: 0.8
            }
            Rectangle {
                visible: line.row.on !== undefined
                anchors {
                    right: parent.right
                    rightMargin: Math.round(20 * HubTheme.u)
                    verticalCenter: parent.verticalCenter
                }
                width: Math.round(52 * HubTheme.u)
                height: Math.round(32 * HubTheme.u)
                radius: height / 2
                color: line.row.on ? (line.focused ? HubTheme.m3onPrimary : HubTheme.m3secondaryContainer) : HubTheme.m3surfaceContainerHighest

                Rectangle {
                    readonly property real inset: Math.round((line.row.on ? 4 : 8) * HubTheme.u)
                    anchors.verticalCenter: parent.verticalCenter
                    height: parent.height - 2 * inset
                    width: height
                    radius: height / 2
                    x: line.row.on ? parent.width - width - inset : inset
                    color: line.row.on ? (line.focused ? HubTheme.m3primary : HubTheme.m3onSecondaryContainer) : HubTheme.m3onSurfaceVariant
                }
            }
            MouseArea {
                id: hover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: event => {
                    if (!line.row.step) {
                        root.press(line.index);
                        return;
                    }
                    root.index = line.index;
                    line.row.step(event.x > value.x + value.width / 2 ? 1 : -1);
                }
            }
        }

        footer: Column {
            width: ListView.view?.width ?? 0
            topPadding: root.facts.length > 0 ? Math.round(16 * HubTheme.u) : 0
            spacing: Math.round(10 * HubTheme.u)

            Repeater {
                model: root.facts

                Item {
                    id: fact
                    required property var modelData
                    width: parent.width
                    height: answer.height

                    HubLabel {
                        x: Math.round(20 * HubTheme.u)
                        text: fact.modelData[0]
                        color: HubTheme.m3onSurfaceVariant
                        font.pixelSize: Math.round(17 * HubTheme.u)
                    }
                    HubLabel {
                        id: answer
                        x: Math.round(200 * HubTheme.u)
                        width: parent.width - x - Math.round(20 * HubTheme.u)
                        text: fact.modelData[1]
                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        maximumLineCount: 3
                        font.pixelSize: Math.round(17 * HubTheme.u)
                    }
                }
            }
        }
    }
}
