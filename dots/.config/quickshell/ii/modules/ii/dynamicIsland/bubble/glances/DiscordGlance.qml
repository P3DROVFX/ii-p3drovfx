pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

Item {
    required property var host
    id: discord
    readonly property real preferredWidth: host.diameter
    readonly property var heroItems: [avatar]

    readonly property var participants: DiscordVoice.participants ?? []
    readonly property bool anyoneSpeaking: discord.participants.some(user => user?.speaking === true)
    readonly property bool muted: DiscordVoice.muted || DiscordVoice.deafened
    readonly property var speaker: {
        const talking = discord.participants.find(user => user?.speaking === true);
        if (talking)
            return talking;
        const selfId = String(DiscordVoice.currentUser?.id ?? "");
        return discord.participants.find(user => String(user?.id ?? "") === selfId)
            ?? discord.participants[0] ?? null;
    }
    readonly property real ringWidth: Math.max(2, Math.round(host.diameter * 0.07))
    readonly property real avatarSize: host.diameter - 2 * (discord.ringWidth + 1)

    Rectangle {
        anchors.centerIn: parent
        width: host.diameter
        height: host.diameter
        radius: width / 2
        color: "transparent"
        border.width: discord.ringWidth
        border.color: discord.muted ? Appearance.colors.colError
            : (discord.anyoneSpeaking ? Appearance.colors.colPrimary : "transparent")
    }

    Item {
        id: avatar
        anchors.centerIn: parent
        width: discord.avatarSize
        height: discord.avatarSize

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: Appearance.colors.colPrimaryContainer
            visible: speakerImage.status !== Image.Ready

            MaterialSymbol {
                anchors.centerIn: parent
                text: discord.muted ? (DiscordVoice.deafened ? "headset_off" : "mic_off") : "headset_mic"
                fill: 1
                iconSize: Math.round(parent.width * 0.55)
                color: Appearance.colors.colOnPrimaryContainer
            }
        }

        Image {
            id: speakerImage
            anchors.fill: parent
            source: DiscordVoice.avatarUrl(discord.speaker, 64)
            sourceSize: Qt.size(64, 64)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: false
        }

        Rectangle {
            id: speakerMask
            anchors.fill: parent
            radius: width / 2
            visible: false
            // Not "=== Ready": a scale change reloads the image, and dropping the layer then segfaults Qt.
            layer.enabled: speakerImage.status !== Image.Null
        }

        MultiEffect {
            anchors.fill: speakerImage
            source: speakerImage
            visible: speakerImage.status === Image.Ready
            maskEnabled: true
            maskSource: speakerMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
    }

    CountBadge {
        diameter: host.diameter
        visible: discord.participants.length > 1
        label: String(discord.participants.length)
    }
}
