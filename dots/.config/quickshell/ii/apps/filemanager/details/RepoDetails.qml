pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Git Repositories contextual details panel (Global Overview + Selected Repo).
 * Matches Expressive File Manager's Details.tsx:RepoDetails.
 */
ColumnLayout {
    id: root

    required property var store

    readonly property var repos: GitService.repos ?? []
    readonly property var identity: GitService.identity ?? ({})
    readonly property var selectedRepo: {
        const sel = String(root.store?.repoSel ?? "");
        return sel ? GitService.repoById(sel) : null;
    }

    readonly property int weekCommitsCount: {
        let total = 0;
        for (let i = 0; i < repos.length; i++) {
            const cs = repos[i].commits ?? [];
            for (let j = 0; j < cs.length; j++) {
                if (Number(cs[j].when || 0) < 60 * 24 * 7)
                    total++;
            }
        }
        return total;
    }

    readonly property int myWeekCommits: {
        const me = String(identity.userName || "").toLowerCase();
        if (!me) return 0;
        let n = 0;
        for (let i = 0; i < repos.length; i++) {
            const cs = repos[i].commits ?? [];
            for (let j = 0; j < cs.length; j++) {
                if (Number(cs[j].when || 0) < 60 * 24 * 7 && String(cs[j].author || "").toLowerCase() === me)
                    n++;
            }
        }
        return n;
    }

    readonly property var topContributors: {
        if (!selectedRepo) return [];
        const counts = {};
        const cs = selectedRepo.commits ?? [];
        for (let i = 0; i < cs.length; i++) {
            const a = String(cs[i].author || "unknown");
            counts[a] = (counts[a] || 0) + 1;
        }
        const arr = [];
        for (const k in counts) arr.push({ author: k, count: counts[k] });
        arr.sort((a, b) => b.count - a.count);
        return arr.slice(0, 6);
    }

    function fmtAgoMin(mins: int): string {
        const m = Math.max(0, Number(mins || 0));
        if (m < 1) return Translation.tr("Never");
        if (m < 60) return `${m}m`;
        const h = Math.floor(m / 60);
        if (h < 24) return `${h}h`;
        return `${Math.floor(h / 24)}d`;
    }

    Layout.fillWidth: true
    spacing: 0

    // ── Global Git Overview (when no repo selected) ─────────────────────
    ColumnLayout {
        visible: !root.selectedRepo
        Layout.fillWidth: true
        spacing: 0

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 176
            radius: 28
            color: FileManagerStyle.colPrimaryContainer

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 4

                StyledText {
                    text: Translation.tr("THIS WEEK")
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesCaption
                    opacity: 0.75
                    color: FileManagerStyle.colOnPrimaryContainer
                }

                StyledText {
                    text: String(root.weekCommitsCount)
                    font.family: FileManagerStyle.fontDigits
                    font.pixelSize: 68
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDigits
                    color: FileManagerStyle.colOnPrimaryContainer
                }

                StyledText {
                    text: `${Translation.tr("commits across")} ${root.repos.length} ${root.repos.length === 1 ? Translation.tr("repo") : Translation.tr("repos")}`
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesWide
                    color: FileManagerStyle.colOnPrimaryContainer
                }

                StyledText {
                    text: `${root.myWeekCommits} ${Translation.tr("by you")} · ${Math.max(0, root.weekCommitsCount - root.myWeekCommits)} ${Translation.tr("by collaborators")}`
                    font.pixelSize: 12
                    opacity: 0.8
                    color: FileManagerStyle.colOnPrimaryContainer
                }
            }
        }

        DetailsSectionTitle { title: Translation.tr("Git identity") }

        DetailsInfoRows {
            rows: [
                { icon: "person", label: "user.name", value: root.identity.userName || "—" },
                { icon: "alternate_email", label: "user.email", value: root.identity.userEmail || "—" },
                { icon: "key", label: Translation.tr("Signing"), value: root.identity.signing || "—" },
                { icon: "hub", label: "GitHub", value: root.identity.ghStatus || "—" }
            ]
        }

        DetailsSectionTitle {
            visible: root.repos.length > 0
            title: Translation.tr("Unpushed")
        }

        ColumnLayout {
            visible: root.repos.length > 0
            Layout.fillWidth: true
            spacing: 4

            Repeater {
                model: root.repos
                delegate: RippleButton {
                    id: unpBtn
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 44
                    buttonRadius: 14
                    padding: 0
                    colBackground: FileManagerStyle.colSurfaceHighest
                    colBackgroundHover: FileManagerStyle.colLayer2Hover
                    onClicked: root.store.repoSel = unpBtn.modelData.id

                    contentItem: RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 14
                        spacing: 8
                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: unpBtn.modelData.name
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            color: FileManagerStyle.colOnSurface
                        }
                        StyledText {
                            text: `↑${GitService.aheadOf(unpBtn.modelData)}`
                            font.family: FileManagerStyle.fontDigits
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesDigits
                            color: FileManagerStyle.colOnSurface
                        }
                    }
                }
            }
        }
    }

    // ── Selected Repo Details ───────────────────────────────────────────
    ColumnLayout {
        visible: !!root.selectedRepo
        Layout.fillWidth: true
        spacing: 0

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            Layout.rightMargin: 4
            text: root.selectedRepo?.name ?? ""
            font.family: FileManagerStyle.fontTitle
            font.pixelSize: 24
            font.weight: Font.Bold
            font.variableAxes: FileManagerStyle.axesDisplay
            color: FileManagerStyle.colOnSurface
        }

        StyledText {
            visible: String(root.selectedRepo?.desc ?? "").length > 0
            Layout.fillWidth: true
            Layout.topMargin: 6
            Layout.leftMargin: 4
            Layout.rightMargin: 4
            wrapMode: Text.WordWrap
            text: root.selectedRepo?.desc ?? ""
            font.pixelSize: 13
            color: FileManagerStyle.colOnSurfaceVariant
        }

        DetailsSectionTitle {
            visible: (root.selectedRepo?.langs ?? []).length > 0
            title: Translation.tr("Languages")
        }

        RowLayout {
            visible: (root.selectedRepo?.langs ?? []).length > 0
            Layout.fillWidth: true
            implicitHeight: 12
            spacing: 3
            Repeater {
                model: root.selectedRepo?.langs ?? []
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Layout.preferredWidth: Math.max(4, Number(modelData.pct || 1))
                    Layout.fillHeight: true
                    topLeftRadius: index === 0 ? 8 : 3
                    bottomLeftRadius: index === 0 ? 8 : 3
                    topRightRadius: index === (root.selectedRepo?.langs ?? []).length - 1 ? 8 : 3
                    bottomRightRadius: index === (root.selectedRepo?.langs ?? []).length - 1 ? 8 : 3
                    color: modelData.color || FileManagerStyle.colPrimary
                }
            }
        }

        Flow {
            visible: (root.selectedRepo?.langs ?? []).length > 0
            Layout.fillWidth: true
            Layout.topMargin: 10
            spacing: 12
            Repeater {
                model: root.selectedRepo?.langs ?? []
                delegate: RowLayout {
                    required property var modelData
                    spacing: 6
                    Rectangle { implicitWidth: 10; implicitHeight: 10; radius: 5; color: modelData.color || FileManagerStyle.colPrimary }
                    StyledText { text: modelData.name; font.pixelSize: 12; font.weight: Font.Bold; color: FileManagerStyle.colOnSurface }
                    StyledText { text: `${modelData.pct}%`; font.pixelSize: 12; color: FileManagerStyle.colSubtext }
                }
            }
        }

        DetailsSectionTitle {
            visible: root.topContributors.length > 0
            title: Translation.tr("Contributors")
            trailing: String(root.topContributors.length)
        }

        ColumnLayout {
            visible: root.topContributors.length > 0
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: root.topContributors
                delegate: RowLayout {
                    required property var modelData
                    readonly property int maxC: root.topContributors.length > 0 ? root.topContributors[0].count : 1
                    Layout.fillWidth: true
                    spacing: 10

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        RowLayout {
                            Layout.fillWidth: true
                            StyledText { Layout.fillWidth: true; elide: Text.ElideRight; text: modelData.author; font.pixelSize: 13; font.weight: Font.Bold; color: FileManagerStyle.colOnSurface }
                            StyledText { text: `${modelData.count} ${Translation.tr("commits")}`; font.pixelSize: 12; font.variableAxes: FileManagerStyle.axesCondensed; color: FileManagerStyle.colSubtext }
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 6
                            radius: 3
                            color: Qt.rgba(FileManagerStyle.colOnSurface.r, FileManagerStyle.colOnSurface.g, FileManagerStyle.colOnSurface.b, 0.08)
                            Rectangle {
                                anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                                width: Math.round(parent.width * (modelData.count / maxC))
                                radius: 3
                                color: FileManagerStyle.colPrimary
                            }
                        }
                    }
                }
            }
        }

        DetailsSectionTitle {
            visible: (root.selectedRepo?.checks ?? []).length > 0
            title: Translation.tr("Checks")
        }

        DetailsInfoRows {
            visible: (root.selectedRepo?.checks ?? []).length > 0
            rows: {
                const list = root.selectedRepo?.checks ?? [];
                const out = [];
                for (let i = 0; i < list.length; i++) {
                    const c = list[i];
                    out.push({
                        icon: c.ok ? "check_circle" : (c.state === "running" ? "pending" : "cancel"),
                        label: c.name,
                        value: c.ok ? Translation.tr("Passed") : (c.state === "running" ? Translation.tr("In progress") : Translation.tr("Failed"))
                    });
                }
                return out;
            }
        }

        DetailsSectionTitle { title: Translation.tr("About") }

        DetailsInfoRows {
            rows: [
                { icon: "account_tree", label: Translation.tr("Default branch"), value: root.selectedRepo?.defaultBranch || "main" },
                { icon: "sell", label: Translation.tr("Latest release"), value: root.selectedRepo?.release || Translation.tr("None yet") },
                { icon: "sync", label: Translation.tr("Last fetch"), value: root.fmtAgoMin(root.selectedRepo?.fetched ?? 0) },
                { icon: "bug_report", label: Translation.tr("Open issues"), value: String(root.selectedRepo?.issues ?? 0) },
                { icon: "call_split", label: Translation.tr("Forks"), value: String(root.selectedRepo?.forks ?? 0) }
            ]
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: 18
            Layout.bottomMargin: 20
            spacing: 8
            RippleButtonWithIcon {
                Layout.fillWidth: true
                implicitHeight: 44
                buttonRadius: 22
                colBackground: FileManagerStyle.colPrimary
                colBackgroundHover: FileManagerStyle.colPrimaryHover
                materialIcon: "folder_open"
                mainText: Translation.tr("Open folder")
                onClicked: if (root.selectedRepo?.folder) root.store.navigate(root.selectedRepo.folder)
            }

            RippleButtonWithIcon {
                Layout.fillWidth: true
                implicitHeight: 44
                buttonRadius: 22
                colBackground: FileManagerStyle.colErrorContainer
                colBackgroundHover: FileManagerStyle.colErrorContainer
                materialIcon: "link_off"
                mainText: Translation.tr("Stop tracking")
                onClicked: {
                    const id = String(root.selectedRepo?.id ?? "");
                    if (!id) return;
                    const cur = (root.store.trackedRepos ?? []).filter(p => p !== id);
                    root.store.trackedRepos = cur;
                    root.store.repoSel = "";
                    if (root.store.savePrefs) root.store.savePrefs();
                    GitService.refresh(cur);
                    root.store.showToast(Translation.tr("Stopped tracking repository"), "link_off", "", null);
                }
            }
        }
    }
}
