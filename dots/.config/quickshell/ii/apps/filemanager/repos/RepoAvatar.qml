pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Circular author avatar matching Expressive File Manager's Repos.tsx:Avatar.
 */
Rectangle {
    id: root

    property string author: ""
    property int size: 30

    readonly property bool isBot: author.toLowerCase().indexOf("bot") >= 0
    readonly property string initials: {
        const s = String(author || "?").trim();
        if (!s) return "?";
        const parts = s.split(/\s+/);
        if (parts.length >= 2)
            return (parts[0][0] + parts[1][0]).toUpperCase();
        return s.slice(0, 2).toUpperCase();
    }
    readonly property var hue: {
        if (isBot) return FileManagerStyle.hueTokens("amber");
        let h = 0;
        for (let i = 0; i < author.length; i++)
            h = (h * 31 + author.charCodeAt(i)) & 0x7fffffff;
        const names = ["primary", "rose", "blue", "tertiary", "violet", "secondary"];
        return FileManagerStyle.hueTokens(names[h % names.length]);
    }

    implicitWidth: size
    implicitHeight: size
    width: size
    height: size
    radius: size / 2
    color: hue.container

    MaterialSymbol {
        visible: root.isBot
        anchors.centerIn: parent
        text: "smart_toy"
        iconSize: Math.round(root.size * 0.55)
        color: root.hue.onContainer
    }

    StyledText {
        visible: !root.isBot
        anchors.centerIn: parent
        text: root.initials
        font.pixelSize: Math.round(root.size * 0.38)
        font.weight: Font.Bold
        font.variableAxes: FileManagerStyle.axesCondensed
        color: root.hue.onContainer
    }
}
