pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Repository detail page with header, connected Fetch/Pull/Push bar,
 * 5-card stats strip, and 4 lazy-loaded tabs (Commits, Branches, Changes, PRs).
 * Matches Expressive File Manager's Repos.tsx:RepoPage.
 */
Item {
    id: root

    required property var store
    required property var menuHost
    required property var repo
    property int paneIndex: 0

    property string activeTab: (repo && (repo.changes ?? []).length > 0) ? "changes" : "commits"
    readonly property bool composerVisible: root.activeTab === "changes" && (root.r.changes ?? []).length > 0
    readonly property int stagedCount: {
        const list = root.r.changes ?? [];
        let n = 0;
        for (let i = 0; i < list.length; i++)
            if (list[i].staged) n++;
        return n;
    }

    clip: true
    readonly property var r: root.repo ?? ({})
    readonly property var hue: FileManagerStyle.hueTokens(r.hue || "primary")
    readonly property int up: GitService.aheadOf(r)
    readonly property int behind: Number(r.behind || 0)
    readonly property var op: (GitService.gitOp && GitService.gitOp.repo === r.id) ? GitService.gitOp : null
    readonly property int openPRs: {
        const list = r.prs ?? [];
        let n = 0;
        for (let i = 0; i < list.length; i++)
            if (list[i].state !== "merged") n++;
        return n;
    }
    readonly property int contributorsCount: {
        const seen = {};
        const cs = r.commits ?? [];
        let n = 0;
        for (let i = 0; i < cs.length; i++) {
            const a = String(cs[i].author || "");
            if (a && !seen[a]) { seen[a] = true; n++; }
        }
        return n;
    }

    function shapeForName(name: string): int {
        switch (name) {
        case "sunny": return MaterialShape.Shape.Sunny;
        case "flower": return MaterialShape.Shape.Flower;
        case "cookie6": return MaterialShape.Shape.Cookie6Sided;
        case "pentagon": return MaterialShape.Shape.Pentagon;
        case "softburst": return MaterialShape.Shape.SoftBurst;
        case "clover4":
        default: return MaterialShape.Shape.Clover4Leaf;
        }
    }

    function openBranchMenu(anchorItem): void {
        if (!root.menuHost) return;
        const brs = root.r.branches ?? [];
        const items = [];
        for (let i = 0; i < brs.length; i++) {
            const b = brs[i];
            items.push({
                icon: b.protected ? "shield" : "account_tree",
                label: b.name,
                checked: b.name === root.r.branch,
                action: () => {
                    GitService.checkout(root.r.id, b.name, res => {
                        if (res && res.ok)
                            root.store.showToast(Translation.tr("Switched to %1").arg(b.name), "account_tree", "", null);
                        else
                            root.store.showToast(String(res?.error || Translation.tr("Checkout failed")), "error", "", null);
                    });
                }
            });
        }
        root.menuHost.openAtItem(anchorItem, [
            items,
            [{
                icon: "add",
                label: Translation.tr("New branch…"),
                action: () => { root.activeTab = "branches"; }
            }]
        ]);
    }

    StyledFlickable {
        id: scrollArea
        anchors.fill: parent
        contentWidth: width
        contentHeight: col.implicitHeight + (root.composerVisible ? 190 : 112)
        clip: true
    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: 28
        anchors.rightMargin: 28
        anchors.topMargin: 20
        spacing: 0

        // ── Header ──────────────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 14

            RippleButton {
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: 4
                implicitWidth: 40
                implicitHeight: 40
                buttonRadius: 20
                padding: 0
                colBackground: "transparent"
                colBackgroundHover: FileManagerStyle.colLayer2Hover
                onClicked: root.store.repoSel = ""

                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "arrow_back"
                    iconSize: 22
                    color: FileManagerStyle.colOnSurface
                }
                StyledToolTip { text: Translation.tr("All repositories") }
            }
            MaterialShapeWrappedMaterialSymbol {
                Layout.alignment: Qt.AlignVCenter
                shape: root.shapeForName(root.r.shape || "clover4")
                text: root.r.visibility === "private" ? "lock" : "book_2"
                iconSize: 28
                padding: 16
                color: root.hue.container
                colSymbol: root.hue.onContainer
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    RowLayout {
                        spacing: 0
                        StyledText {
                            text: `${root.r.owner || "local"}/`
                            font.family: FileManagerStyle.fontTitle
                            font.pixelSize: 36
                            font.weight: Font.Normal
                            color: FileManagerStyle.colOnSurfaceVariant
                        }
                        StyledText {
                            text: root.r.name || ""
                            font.family: FileManagerStyle.fontTitle
                            font.pixelSize: 36
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesDisplay
                            color: FileManagerStyle.colOnSurface
                        }
                    }

                    Rectangle {
                        Layout.alignment: Qt.AlignVCenter
                        implicitHeight: 26
                        implicitWidth: visLbl.implicitWidth + 20
                        radius: 13
                        color: FileManagerStyle.colSurfaceHighest
                        StyledText {
                            id: visLbl
                            anchors.centerIn: parent
                            text: String(root.r.visibility || "local")
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnSurface
                        }
                    }

                    RepoCiChip {
                        Layout.alignment: Qt.AlignVCenter
                        ci: root.r.ci || "unknown"
                    }

                    Item { Layout.fillWidth: true }
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 12

                    RowLayout {
                        spacing: 4
                        MaterialSymbol { text: "folder"; iconSize: 14; color: FileManagerStyle.colSubtext }
                        StyledText {
                            text: root.r.folder || ""
                            font.pixelSize: 12
                            font.variableAxes: FileManagerStyle.axesCondensed
                            color: FileManagerStyle.colSubtext
                        }
                    }

                    RowLayout {
                        visible: String(root.r.remoteUrl || "").length > 0
                        spacing: 4
                        MaterialSymbol { text: "link"; iconSize: 14; color: FileManagerStyle.colSubtext }
                        StyledText {
                            text: root.r.remoteUrl || ""
                            font.pixelSize: 12
                            font.variableAxes: FileManagerStyle.axesCondensed
                            color: FileManagerStyle.colSubtext
                        }
                    }
                }
            }
        }

        // ── Action bar ──────────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 20
            spacing: 8

            // Branch selector
            RippleButton {
                id: branchBtn
                implicitHeight: 44
                implicitWidth: branchBtnRow.implicitWidth + 28
                buttonRadius: 16
                padding: 0
                colBackground: FileManagerStyle.colSecondaryContainer
                colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                onClicked: root.openBranchMenu(branchBtn)

                contentItem: Item {
                    anchors.fill: parent
                    RowLayout {
                        id: branchBtnRow
                        anchors.centerIn: parent
                        spacing: 8
                        MaterialSymbol { text: "account_tree"; iconSize: 19; color: FileManagerStyle.colOnSecondaryContainer }
                        StyledText {
                            text: root.r.branch || "main"
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesCondensed
                            color: FileManagerStyle.colOnSecondaryContainer
                        }
                        MaterialSymbol { text: "unfold_more"; iconSize: 18; color: FileManagerStyle.colOnSecondaryContainer }
                    }
                }
                StyledToolTip { requireOverlay: false; text: Translation.tr("Switch branch") }
            }

            // Connected Fetch / Pull / Push pill group
            RowLayout {
                spacing: 3

                Repeater {
                    model: [
                        { op: "fetch", icon: "sync", label: Translation.tr("Fetch"), n: 0 },
                        { op: "pull", icon: "cloud_download", label: Translation.tr("Pull"), n: root.behind },
                        { op: "push", icon: "cloud_upload", label: Translation.tr("Push"), n: root.up }
                    ]
                    delegate: RippleButton {
                        id: opBtn
                        required property var modelData
                        required property int index

                        readonly property bool isPushHi: modelData.op === "push" && root.up > 0
                        readonly property bool isPullHi: modelData.op === "pull" && root.behind > 0
                        readonly property color fg: isPushHi ? FileManagerStyle.colOnPrimary
                            : isPullHi ? FileManagerStyle.colOnAmberContainer
                            : FileManagerStyle.colOnSurface

                        enabled: !GitService.gitOp
                        opacity: enabled ? 1.0 : 0.6
                        implicitHeight: 44
                        implicitWidth: opRow.implicitWidth + 36
                        topLeftRadius: index === 0 ? 22 : 6
                        bottomLeftRadius: index === 0 ? 22 : 6
                        topRightRadius: index === 2 ? 22 : 6
                        bottomRightRadius: index === 2 ? 22 : 6
                        padding: 0
                        colBackground: isPushHi ? FileManagerStyle.colPrimary
                            : isPullHi ? FileManagerStyle.colAmberContainer
                            : FileManagerStyle.colSurfaceHigh
                        colBackgroundHover: isPushHi ? FileManagerStyle.colPrimaryHover
                            : FileManagerStyle.colSurfaceHighest

                        onClicked: GitService.runGitOp(root.r.id, opBtn.modelData.op, res => {
                            if (res && res.ok)
                                root.store.showToast(`${opBtn.modelData.label} ${Translation.tr("completed")}`, opBtn.modelData.icon, "", null);
                            else
                                root.store.showToast(String(res?.error || `${opBtn.modelData.label} ${Translation.tr("failed")}`), "error", "", null);
                        })

                        contentItem: Item {
                            anchors.fill: parent
                            RowLayout {
                                id: opRow
                                anchors.centerIn: parent
                                spacing: 7
                                MaterialSymbol { text: opBtn.modelData.icon; iconSize: 19; color: opBtn.fg }
                                StyledText {
                                    text: opBtn.modelData.label
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                    font.variableAxes: FileManagerStyle.axesRound
                                    color: opBtn.fg
                                }
                                StyledText {
                                    visible: opBtn.modelData.n > 0
                                    text: String(opBtn.modelData.n)
                                    font.family: FileManagerStyle.fontDigits
                                    font.pixelSize: 16
                                    font.weight: Font.Bold
                                    font.variableAxes: FileManagerStyle.axesDigits
                                    color: opBtn.fg
                                }
                            }
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true }

            RippleButton {
                implicitWidth: 40; implicitHeight: 40; buttonRadius: 20; padding: 0
                colBackground: "transparent"; colBackgroundHover: FileManagerStyle.colLayer2Hover
                onClicked: root.store.navigate(root.r.folder, root.paneIndex)
                contentItem: MaterialSymbol { anchors.centerIn: parent; text: "folder_open"; iconSize: 20; color: FileManagerStyle.colOnSurface }
                StyledToolTip { text: Translation.tr("Open folder") }
            }

            RippleButton {
                implicitWidth: 40; implicitHeight: 40; buttonRadius: 20; padding: 0
                colBackground: "transparent"; colBackgroundHover: FileManagerStyle.colLayer2Hover
                onClicked: {
                    Quickshell.execDetached(["sh", "-c", `cd "$1" && \${TERMINAL:-kitty} &`, "_", root.r.folder]);
                    root.store.showToast(Translation.tr("Terminal opened at %1").arg(root.r.name), "terminal", "", null);
                }
                contentItem: MaterialSymbol { anchors.centerIn: parent; text: "terminal"; iconSize: 20; color: FileManagerStyle.colOnSurface }
                StyledToolTip { text: Translation.tr("Open in terminal") }
            }

            RippleButton {
                visible: root.r.owner && root.r.owner !== "local"
                implicitWidth: 40; implicitHeight: 40; buttonRadius: 20; padding: 0
                colBackground: "transparent"; colBackgroundHover: FileManagerStyle.colLayer2Hover
                onClicked: {
                    Qt.openUrlExternally(`https://github.com/${root.r.owner}/${root.r.name}`);
                }
                contentItem: MaterialSymbol { anchors.centerIn: parent; text: "open_in_new"; iconSize: 20; color: FileManagerStyle.colOnSurface }
                StyledToolTip { text: Translation.tr("Open on GitHub") }
            }
        }

        // Live wavy progress banner during active git op
        Rectangle {
            visible: !!root.op
            Layout.fillWidth: true
            Layout.topMargin: 12
            implicitHeight: 48
            radius: 18
            color: FileManagerStyle.colSurfaceContainer

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                spacing: 12

                StyledText {
                    text: root.op?.op === "push" ? Translation.tr("Pushing to origin/%1").arg(root.r.branch)
                        : root.op?.op === "pull" ? Translation.tr("Pulling from origin")
                        : Translation.tr("Fetching origin")
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesRound
                    color: FileManagerStyle.colOnSurface
                }

                M3EWavyProgressBar {
                    Layout.fillWidth: true
                    value: Number(root.op?.progress || 0.25)
                    running: !!root.op
                }

                StyledText {
                    Layout.preferredWidth: 48
                    horizontalAlignment: Text.AlignRight
                    text: `${Math.round(Number(root.op?.progress || 0) * 100)}%`
                    font.family: FileManagerStyle.fontDigits
                    font.pixelSize: 18
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDigits
                    color: FileManagerStyle.colOnSurface
                }
            }
        }

        // ── 5-Card Stats Strip ──────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 20
            spacing: 6

            Repeater {
                model: [
                    { l: Translation.tr("Commits"), v: (root.r.commits ?? []).length, i: "commit" },
                    { l: Translation.tr("Branches"), v: (root.r.branches ?? []).length, i: "account_tree" },
                    { l: Translation.tr("Open PRs"), v: root.openPRs, i: "merge" },
                    { l: Translation.tr("Contributors"), v: root.contributorsCount, i: "group" },
                    { l: Translation.tr("Stars"), v: Number(root.r.stars || 0), i: "star" }
                ]
                delegate: Rectangle {
                    required property var modelData
                    required property int index
                    readonly property color fg: index === 0 ? FileManagerStyle.colOnPrimaryContainer : FileManagerStyle.colOnSurface

                    Layout.fillWidth: true
                    implicitHeight: 88
                    topLeftRadius: index === 0 ? 22 : 6
                    bottomLeftRadius: index === 0 ? 22 : 6
                    topRightRadius: index === 4 ? 22 : 6
                    bottomRightRadius: index === 4 ? 22 : 6
                    color: index === 0 ? FileManagerStyle.colPrimaryContainer : FileManagerStyle.colSurfaceContainer

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        anchors.topMargin: 12
                        anchors.bottomMargin: 12
                        spacing: 4

                        RowLayout {
                            spacing: 4
                            MaterialSymbol { text: modelData.i; iconSize: 14; color: fg; opacity: 0.8 }
                            StyledText {
                                text: modelData.l
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: fg
                                opacity: 0.8
                            }
                        }

                        StyledText {
                            text: String(modelData.v)
                            font.family: FileManagerStyle.fontDigits
                            font.pixelSize: 34
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesDigits
                            color: fg
                        }
                    }
                }
            }
        }

        // ── Tabs ────────────────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 24
            spacing: 4

            Repeater {
                model: [
                    { k: "commits", l: Translation.tr("Commits"), n: (root.r.commits ?? []).length },
                    { k: "branches", l: Translation.tr("Branches"), n: (root.r.branches ?? []).length },
                    { k: "changes", l: Translation.tr("Changes"), n: (root.r.changes ?? []).length },
                    { k: "prs", l: Translation.tr("Pull requests"), n: root.openPRs }
                ]
                delegate: RippleButton {
                    id: tabBtn
                    required property var modelData
                    readonly property bool isSel: root.activeTab === modelData.k

                    implicitHeight: 48
                    implicitWidth: tabRow.implicitWidth + 32
                    topLeftRadius: 16
                    topRightRadius: 16
                    bottomLeftRadius: 0
                    bottomRightRadius: 0
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: Qt.rgba(FileManagerStyle.colOnSurface.r, FileManagerStyle.colOnSurface.g, FileManagerStyle.colOnSurface.b, 0.05)
                    onClicked: root.activeTab = tabBtn.modelData.k

                    contentItem: Item {
                        anchors.fill: parent
                        RowLayout {
                            id: tabRow
                            anchors.centerIn: parent
                            spacing: 8

                            StyledText {
                                text: tabBtn.modelData.l
                                font.pixelSize: 14
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesRound
                                color: tabBtn.isSel ? FileManagerStyle.colPrimary : FileManagerStyle.colOnSurfaceVariant
                            }

                            Rectangle {
                                implicitHeight: 20
                                implicitWidth: Math.max(20, badgeLbl.implicitWidth + 12)
                                radius: 10
                                color: tabBtn.isSel ? FileManagerStyle.colPrimary
                                     : (tabBtn.modelData.k === "changes" && tabBtn.modelData.n > 0) ? FileManagerStyle.colAmberContainer
                                     : FileManagerStyle.colSurfaceHighest

                                StyledText {
                                    id: badgeLbl
                                    anchors.centerIn: parent
                                    text: String(tabBtn.modelData.n)
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                    font.variableAxes: FileManagerStyle.axesCondensed
                                    color: tabBtn.isSel ? FileManagerStyle.colOnPrimary
                                         : (tabBtn.modelData.k === "changes" && tabBtn.modelData.n > 0) ? FileManagerStyle.colOnAmberContainer
                                         : FileManagerStyle.colOnSurfaceVariant
                                }
                            }
                        }

                        Rectangle {
                            visible: tabBtn.isSel
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            anchors.bottom: parent.bottom
                            height: 3
                            topLeftRadius: 2
                            topRightRadius: 2
                            color: FileManagerStyle.colPrimary
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 2
            radius: 1
            color: Qt.rgba(FileManagerStyle.colOnSurface.r, FileManagerStyle.colOnSurface.g, FileManagerStyle.colOnSurface.b, 0.06)
        }

        // ── Active Subpage (Loader: only active tab is mounted) ─────────
        Loader {
            Layout.fillWidth: true
            Layout.topMargin: 12
            sourceComponent: root.activeTab === "commits" ? commitsComp
                : root.activeTab === "branches" ? branchesComp
                : root.activeTab === "changes" ? changesComp
                : prsComp
        }
    }
    }

    // Sticky bottom Commit Composer (always visible on Changes tab when dirty)
    Loader {
        active: root.composerVisible
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 28
        anchors.rightMargin: 28
        anchors.bottomMargin: 14
        z: 10

        sourceComponent: Rectangle {
            id: composerBox
            readonly property bool canCommit: root.stagedCount > 0 && stickyMsgInput.text.trim().length > 0

            function doCommit(): void {
                if (!canCommit) return;
                const msg = stickyMsgInput.text.trim();
                GitService.commit(root.r.id, msg, res => {
                    if (res && res.ok) {
                        stickyMsgInput.text = "";
                        root.store.showToast(Translation.tr("Committed to %1").arg(root.r.branch), "commit", "", null);
                    } else {
                        root.store.showToast(String(res?.error || Translation.tr("Commit failed")), "error", "", null);
                    }
                });
            }

            implicitHeight: composerCol.implicitHeight + 24
            radius: 26
            color: FileManagerStyle.colSurfaceHigh

            ColumnLayout {
                id: composerCol
                anchors.fill: parent
                anchors.margins: 12
                spacing: 8

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 56
                    radius: 18
                    color: FileManagerStyle.colSurfaceHighest

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 12

                        MaterialShapeWrappedMaterialSymbol {
                            shape: stickyMsgInput.text.trim().length > 0 ? MaterialShape.Shape.Sunny : MaterialShape.Shape.Clover4Leaf
                            text: "edit_note"
                            iconSize: 18
                            padding: 8
                            color: FileManagerStyle.colPrimaryContainer
                            colSymbol: FileManagerStyle.colOnPrimaryContainer
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            StyledText {
                                text: Translation.tr("Commit message")
                                font.pixelSize: 11
                                font.weight: Font.Bold
                                color: FileManagerStyle.colOnSurfaceVariant
                            }

                            StyledTextInput {
                                id: stickyMsgInput
                                Layout.fillWidth: true
                                font.pixelSize: 14
                                font.weight: Font.Bold
                                Keys.onReturnPressed: (event) => {
                                    if (event.modifiers & Qt.ControlModifier) {
                                        composerBox.doCommit();
                                        event.accepted = true;
                                    }
                                }

                                StyledText {
                                    visible: stickyMsgInput.text.length === 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    text: Translation.tr("feat: describe what changed")
                                    font.pixelSize: 14
                                    font.weight: Font.Medium
                                    color: FileManagerStyle.colSubtext
                                }
                            }
                        }

                        StyledText {
                            text: "Ctrl ↵"
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                            color: FileManagerStyle.colSubtext
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    StyledText {
                        Layout.fillWidth: true
                        Layout.leftMargin: 8
                        text: `${root.stagedCount} ${Translation.tr("of")} ${(root.r.changes ?? []).length} ${Translation.tr("files staged")} · ${GitService.identity?.userName || "git"}`
                        font.pixelSize: 12
                        color: FileManagerStyle.colSubtext
                    }

                    RippleButtonWithIcon {
                        enabled: composerBox.canCommit
                        opacity: enabled ? 1.0 : 0.4
                        implicitHeight: 44
                        buttonRadius: 22
                        horizontalPadding: 20
                        colBackground: FileManagerStyle.colPrimary
                        colBackgroundHover: FileManagerStyle.colPrimaryHover
                        materialIcon: "commit"
                        mainText: `${Translation.tr("Commit to")} ${root.r.branch || "main"}`
                        onClicked: composerBox.doCommit()
                    }
                }
            }
        }
    }

    Component {
        id: commitsComp
        CommitsTab { store: root.store; repo: root.r }
    }
    Component {
        id: branchesComp
        BranchesTab { store: root.store; repo: root.r }
    }
    Component {
        id: changesComp
        ChangesTab { store: root.store; repo: root.r }
    }
    Component {
        id: prsComp
        PRsTab { store: root.store; repo: root.r }
    }
}
