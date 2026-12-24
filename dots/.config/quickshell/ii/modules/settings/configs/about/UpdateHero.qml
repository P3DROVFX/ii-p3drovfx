pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.services.maintenance
import qs.modules.common
import qs.modules.common.widgets

NeuralCard {
    id: root

    required property string forkLabel
    required property bool onP3drovfx
    required property string repoUrl
    signal updateRequested()
    signal updateFeedbackFinished()
    signal featuresRequested()

    readonly property bool compact: width < 720
    readonly property int inset: compact ? 20 : 30
    readonly property int badgeSize: Math.round(compact ? Math.min(112, width * 0.22) : Math.min(194, width * 0.20))
    readonly property int textWidth: Math.max(1, mark.x - inset - 16)
    implicitHeight: actions.y + actions.implicitHeight + inset

    // No answer only counts as a failure once the remote has been asked.
    property bool asked: ShellUpdates.probed
    onBusyChanged: if (busy) asked = true
    busy: ShellUpdates.checking
    outcome: ShellUpdates.hasUpdate ? NeuralCard.Outcome.Found
        : ShellUpdates.remoteCommit === "" && asked ? NeuralCard.Outcome.Failed : NeuralCard.Outcome.Settled
    target: update
    hoverPosition: Qt.point(mark.x + mark.width / 2, mark.y + mark.height / 2)

    // The background is a shortcut to check, never to start an install.
    interactive: true
    accessibleName: Translation.tr("Check now")
    onClicked: ShellUpdates.refresh()

    // The installer runs in a detached terminal. Only its launch has a
    // visible lifetime here. Never delay the terminal or imply progress.
    onSweepFinished: updateFeedbackFinished()

    Item {
        id: mark
        width: root.badgeSize
        height: width
        x: root.width - width - root.inset - (root.compact ? 0 : 10)
        y: root.compact ? root.inset : Math.round((root.height - height) / 2)

        MaterialShape {
            visible: !root.onP3drovfx
            anchors.fill: parent
            color: Appearance.colors.colPrimary
            shape: visible && !Appearance.reducedMotion && root.hovered ? MaterialShape.Cookie12Sided : MaterialShape.Cookie9Sided
        }

        Item {
            anchors.centerIn: parent
            width: Math.round(mark.width * (root.onP3drovfx ? 0.85 : 0.72))
            height: width

            Image {
                anchors.fill: parent
                visible: root.onP3drovfx
                source: visible ? "file://" + Quickshell.shellPath("assets/icons/ii-p3drovfx.png") : ""
                sourceSize: Qt.size(384, 384)
                fillMode: Image.PreserveAspectFit
                mipmap: true
            }
            IconImage {
                anchors.fill: parent
                visible: ShellUpdates.activeFork === "end4"
                source: visible ? Quickshell.iconPath("illogical-impulse") : ""
            }
            CustomIcon {
                anchors.fill: parent
                visible: ShellUpdates.activeFork === "vynx" || ShellUpdates.activeFork === "upstream"
                source: "ii-vynx"
            }
            MaterialSymbol {
                anchors.centerIn: parent
                visible: !root.onP3drovfx && !["end4", "vynx", "upstream"].includes(ShellUpdates.activeFork)
                iconSize: Math.round(parent.width * 0.8)
                text: "hub"
                color: Appearance.colors.colOnPrimary
            }
        }
    }

    StyledText {
        id: title
        x: root.inset
        y: root.inset - 5
        width: Math.min(implicitWidth, root.textWidth)
        text: root.forkLabel
        textFormat: Text.PlainText
        font.family: Appearance.font.family.title
        font.pixelSize: Appearance.font.pixelSize.huge + (root.compact ? 10 : 22)
        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 880, wdth: 118 })
        color: Appearance.colors.colOnSurface
        elide: Text.ElideRight
        HoverHandler { id: titleHover }
        StyledToolTip { text: title.text; extraVisibleCondition: title.truncated && titleHover.hovered }
    }

    NeuralPill {
        id: branch
        readonly property bool belowTitle: visible && title.width + 12 + width > root.textWidth
        visible: label !== ""
        width: Math.min(implicitWidth, root.textWidth)
        x: belowTitle ? root.inset : title.x + title.width + 12
        y: belowTitle ? title.y + title.height + 6 : title.y + Math.round((title.height - height) / 2)
        icon: "call_split"
        label: ShellUpdates.activeBranch
        accented: true
    }

    Flow {
        id: status
        x: root.inset
        y: (branch.belowTitle ? branch.y + branch.height : title.y + title.height) + 10
        width: root.textWidth
        spacing: 10

        Row {
            spacing: 6
            height: 28

            MaterialLoadingIndicator {
                anchors.verticalCenter: parent.verticalCenter
                visible: ShellUpdates.checking
                loading: visible && !Appearance.reducedMotion
                implicitSize: 18
            }
            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                visible: !ShellUpdates.checking
                text: ShellUpdates.hasUpdate ? "deployed_code_update" : ShellUpdates.remoteCommit !== "" ? "check_circle" : ShellUpdates.probed ? "cloud_off" : "help"
                fill: 1
                iconSize: 20
                color: Appearance.colors.colPrimary
            }
            StyledText {
                height: 28
                text: {
                    if (ShellUpdates.checking)
                        return Translation.tr("Checking…");
                    if (ShellUpdates.remoteCommit === "")
                        return ShellUpdates.probed ? Translation.tr("Remote unreachable") : Translation.tr("Not checked yet");
                    if (!ShellUpdates.hasUpdate)
                        return Translation.tr("Up to date");
                    return ShellUpdates.commitsBehind > 0 ? Translation.tr("%1 commits behind").arg(ShellUpdates.commitsBehind) : Translation.tr("Update available");
                }
                font.weight: Font.DemiBold
                color: Appearance.colors.colOnSurface
            }
        }
        NeuralPill {
            visible: ShellUpdates.lastCheck > 0
            width: Math.min(implicitWidth, status.width)
            icon: "history"
            readonly property date checked: new Date(ShellUpdates.lastCheck)
            readonly property var locale: Qt.locale(Translation.languageCode)
            readonly property string time: checked.toLocaleTimeString(locale, Config.options.time.format)
            label: checked.toLocaleDateString(locale, "d MMM") + " · " + time
            tip: Translation.tr("Last checked %1").arg(checked.toLocaleDateString(locale, Config.options.time.dateWithYearFormat) + " · " + time)
        }
    }

    GridLayout {
        id: actions
        enabled: !root.sweeping
        x: root.inset
        y: Math.max(status.y + status.height + 22, root.compact ? mark.y + mark.height + 12 : 0)
        readonly property real available: root.compact ? root.width - 2 * root.inset : root.textWidth
        readonly property int count: root.repoUrl !== "" ? 4 : 3
        readonly property real rowWidth: update.implicitWidth + check.implicitWidth + features.implicitWidth
            + (root.repoUrl !== "" ? github.implicitWidth : 0) + (count - 1) * columnSpacing
        readonly property real pairedWidth: count === 4
            ? Math.max(update.implicitWidth, github.implicitWidth) + Math.max(check.implicitWidth, features.implicitWidth) + columnSpacing
            : Math.max(check.implicitWidth + features.implicitWidth + columnSpacing, update.implicitWidth)
        columns: rowWidth <= available ? count : pairedWidth <= available ? 2 : 1
        columnSpacing: 8
        rowSpacing: 8
        width: Math.min(available, implicitWidth)

        NeuralButton {
            id: update
            Layout.fillWidth: true
            Layout.columnSpan: actions.columns === 2 && actions.count === 3 ? 2 : 1
            tone: NeuralButton.Tone.Primary
            emphasized: root.found
            mainText: ShellUpdates.hasUpdate ? Translation.tr("Update now") : Translation.tr("Update")
            onClicked: {
                root.updateRequested()
                update.sweep()
                root.sweep()
            }
            StyledToolTip {
                font.pixelSize: Appearance.font.pixelSize.smaller - 1
                maxTextWidth: 240
                text: Translation.tr("Confirm the update in the terminal.")
            }
        }
        NeuralButton {
            id: check
            Layout.fillWidth: true
            materialIcon: "refresh"
            iconMotion: NeuralButton.IconMotion.Turn
            mainText: Translation.tr("Check now")
            busy: ShellUpdates.checking
            onClicked: ShellUpdates.refresh()
        }
        NeuralButton {
            id: github
            Layout.fillWidth: true
            visible: root.repoUrl !== ""
            materialIcon: "open_in_new"
            iconMotion: NeuralButton.IconMotion.Lean
            readonly property bool compare: ShellUpdates.hasUpdate && ShellUpdates.compareUrl !== ""
            mainText: compare ? Translation.tr("Compare on GitHub") : Translation.tr("GitHub")
            onClicked: Qt.openUrlExternally(compare ? ShellUpdates.compareUrl : root.repoUrl)
        }
        NeuralButton {
            id: features
            Layout.fillWidth: true
            readonly property bool coreMissing: FeatureDeps.requiredMissing.length > 0
            tone: coreMissing ? NeuralButton.Tone.Danger : NeuralButton.Tone.Tonal
            materialIcon: coreMissing ? "warning" : "extension"
            iconMotion: coreMissing ? NeuralButton.IconMotion.Still : NeuralButton.IconMotion.Lift
            mainText: Translation.tr("Optional features")
            onClicked: root.featuresRequested()
            StyledToolTip {
                text: features.coreMissing ? Translation.tr("Core packages are missing") : Translation.tr("Packages some features need on top of the base install")
            }
        }
    }
}
