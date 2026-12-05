pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Repositories Overview page matching Expressive File Manager's Repos.tsx:Overview.
 */
StyledFlickable {
    id: root

    required property var store
    property int paneIndex: 0
    signal openRegister()

    contentWidth: width
    contentHeight: col.implicitHeight + 112
    clip: true

    readonly property var repos: GitService.repos ?? []
    readonly property var identity: GitService.identity ?? ({})
    readonly property bool isInitialLoading: GitService.loading && root.repos.length === 0 && (root.store?.trackedRepos?.length ?? 0) > 0

    readonly property int totalUnpushed: {
        let s = 0;
        for (let i = 0; i < repos.length; i++)
            s += GitService.aheadOf(repos[i]);
        return s;
    }

    readonly property int totalDirty: {
        let s = 0;
        for (let i = 0; i < repos.length; i++)
            s += (repos[i].changes ?? []).length;
        return s;
    }

    readonly property var attentionRepos: {
        const out = [];
        for (let i = 0; i < repos.length; i++) {
            const r = repos[i];
            if (GitService.aheadOf(r) > 0 || (r.changes ?? []).length > 0 || r.ci === "failing" || Number(r.behind || 0) > 0)
                out.push(r);
        }
        return out;
    }

    readonly property var latestFeed: {
        const all = [];
        for (let i = 0; i < repos.length; i++) {
            const r = repos[i];
            const cs = r.commits ?? [];
            for (let j = 0; j < cs.length && j < 10; j++)
                all.push({ c: cs[j], r: r });
        }
        all.sort((a, b) => Number(a.c.when || 0) - Number(b.c.when || 0));
        return all.slice(0, 7);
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

    function fmtAgoMin(mins: int): string {
        const m = Math.max(0, Number(mins || 0));
        if (m < 1) return Translation.tr("just now");
        if (m < 60) return `${m}m`;
        const h = Math.floor(m / 60);
        if (h < 24) return `${h}h`;
        const d = Math.floor(h / 24);
        return `${d}d`;
    }

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: 28
        anchors.rightMargin: 28
        anchors.topMargin: 24
        spacing: 0

        // ── Header ──────────────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: 16

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: 1
                spacing: 4

                RowLayout {
                    spacing: 8
                    RepoAvatar {
                        author: root.identity.ghUser || root.identity.userName || "git"
                        size: 20
                    }
                    StyledText {
                        text: root.identity.ghLoggedIn
                            ? `github.com/${root.identity.ghUser} · ${Translation.tr("signed in with")} ${root.identity.ghProtocol || "gh"}`
                            : (root.identity.ghStatus || Translation.tr("Local Git · gh CLI not signed in"))
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        font.variableAxes: FileManagerStyle.axesCondensed
                        color: FileManagerStyle.colOnSurfaceVariant
                    }
                }

                StyledText {
                    text: Translation.tr("Repositories")
                    font.family: FileManagerStyle.fontTitle
                    font.pixelSize: 42
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDisplay
                    color: FileManagerStyle.colOnSurface
                }

                StyledText {
                    text: `${root.repos.length} ${Translation.tr("tracked")} · ${root.totalUnpushed} ${root.totalUnpushed === 1 ? Translation.tr("unpushed commit") : Translation.tr("unpushed commits")} · ${root.totalDirty} ${root.totalDirty === 1 ? Translation.tr("uncommitted change") : Translation.tr("uncommitted changes")}`
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    color: FileManagerStyle.colSubtext
                }
            }
            Item { Layout.fillWidth: true; Layout.minimumWidth: 16 }

            RippleButtonWithIcon {
                Layout.alignment: Qt.AlignBottom
                implicitHeight: 48
                buttonRadius: 24
                horizontalPadding: 20
                colBackground: FileManagerStyle.colPrimary
                colBackgroundHover: FileManagerStyle.colPrimaryHover
                colText: FileManagerStyle.colOnPrimary
                materialIcon: "add_link"
                mainText: Translation.tr("Track a project")
                onClicked: root.openRegister()
            }
        }

        // ── Needs attention ─────────────────────────────────────────────
        ColumnLayout {
            visible: root.attentionRepos.length > 0
            Layout.fillWidth: true
            Layout.topMargin: 24
            spacing: 3

            StyledText {
                Layout.leftMargin: 4
                Layout.bottomMargin: 5
                text: Translation.tr("NEEDS ATTENTION")
                font.pixelSize: 11
                font.weight: Font.Bold
                font.variableAxes: FileManagerStyle.axesCaption
                color: FileManagerStyle.colOnSurfaceVariant
            }

            Repeater {
                model: root.attentionRepos
                delegate: Rectangle {
                    id: attRow
                    required property var modelData
                    required property int index

                    readonly property int up: GitService.aheadOf(modelData)
                    readonly property int chg: (modelData.changes ?? []).length
                    readonly property int beh: Number(modelData.behind || 0)
                    readonly property bool isFirst: index === 0
                    readonly property bool isLast: index === root.attentionRepos.length - 1
                    readonly property var hue: FileManagerStyle.hueTokens(modelData.hue || "primary")

                    Layout.fillWidth: true
                    implicitHeight: 58
                    topLeftRadius: isFirst ? 22 : 6
                    topRightRadius: isFirst ? 22 : 6
                    bottomLeftRadius: isLast ? 22 : 6
                    bottomRightRadius: isLast ? 22 : 6
                    color: FileManagerStyle.colSurfaceContainer

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 10
                        spacing: 12

                        MaterialShapeWrappedMaterialSymbol {
                            shape: root.shapeForName(attRow.modelData.shape || "clover4")
                            text: "commit"
                            iconSize: 18
                            padding: 8
                            color: attRow.hue.container
                            colSymbol: attRow.hue.onContainer
                        }

                        Item {
                            id: attClickable
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            scale: attMouse.pressed ? 0.99 : 1.0
                            Behavior on scale {
                                enabled: !FileManagerStyle.reducedMotion
                                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                            }

                            MouseArea {
                                id: attMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.store.repoSel = attRow.modelData.id
                            }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 4
                                anchors.rightMargin: 4
                                spacing: 1

                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: attRow.modelData.name
                                    font.pixelSize: 14
                                    font.weight: Font.Bold
                                    font.variableAxes: FileManagerStyle.axesRound
                                    color: attMouse.containsMouse ? FileManagerStyle.colPrimary : FileManagerStyle.colOnSurface
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: {
                                        const parts = [];
                                        if (attRow.up > 0) parts.push(`${attRow.up} ${Translation.tr("to push")}`);
                                        if (attRow.beh > 0) parts.push(`${attRow.beh} ${Translation.tr("to pull")}`);
                                        if (attRow.chg > 0) parts.push(`${attRow.chg} ${Translation.tr("uncommitted")}`);
                                        if (attRow.modelData.ci === "failing") parts.push(Translation.tr("checks failing"));
                                        return parts.join(" · ");
                                    }
                                    font.pixelSize: 12
                                    color: attMouse.containsMouse ? FileManagerStyle.colOnSurfaceVariant : FileManagerStyle.colSubtext
                                }
                            }
                        }

                        RippleButtonWithIcon {
                            visible: attRow.chg > 0
                            implicitHeight: 34
                            buttonRadius: 17
                            horizontalPadding: 12
                            colBackground: FileManagerStyle.colSecondaryContainer
                            colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                            materialIcon: "edit_note"
                            mainText: Translation.tr("Review")
                            onClicked: root.store.repoSel = attRow.modelData.id
                        }

                        RippleButtonWithIcon {
                            visible: attRow.up > 0
                            implicitHeight: 34
                            buttonRadius: 17
                            horizontalPadding: 12
                            colBackground: FileManagerStyle.colPrimary
                            colBackgroundHover: FileManagerStyle.colPrimaryHover
                            colText: FileManagerStyle.colOnPrimary
                            materialIcon: "cloud_upload"
                            mainText: `${Translation.tr("Push")} ${attRow.up}`
                            onClicked: GitService.runGitOp(attRow.modelData.id, "push", res => {
                                if (res && res.ok)
                                    root.store.showToast(Translation.tr("Pushed %1").arg(attRow.modelData.name), "cloud_upload", "", null);
                                else
                                    root.store.showToast(String(res?.error || Translation.tr("Push failed")), "error", "", null);
                            })
                        }
                    }
                }
            }
        }

        // ── Loading state (when tracked repos exist and git_helper is still scanning) ─
        Rectangle {
            visible: root.isInitialLoading
            Layout.fillWidth: true
            Layout.topMargin: 24
            implicitHeight: 180
            radius: 28
            color: FileManagerStyle.colSurfaceContainer

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 12

                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    text: "sync"
                    iconSize: 32
                    color: FileManagerStyle.colPrimary
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Translation.tr("Scanning repositories…")
                    font.pixelSize: 15
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesRound
                    color: FileManagerStyle.colOnSurface
                }
            }
        }

        // ── Empty state (no tracked repositories yet) ───────────────────
        Rectangle {
            visible: !root.isInitialLoading && root.repos.length === 0
            Layout.fillWidth: true
            Layout.topMargin: 24
            implicitHeight: emptyCol.implicitHeight + 56
            radius: 28
            color: FileManagerStyle.colSurfaceContainer

            ColumnLayout {
                id: emptyCol
                anchors.centerIn: parent
                width: Math.min(parent.width - 48, 460)
                spacing: 12

                MaterialShapeWrappedMaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    shape: MaterialShape.Shape.Clover4Leaf
                    text: "commit"
                    iconSize: 32
                    padding: 18
                    color: FileManagerStyle.colPrimaryContainer
                    colSymbol: FileManagerStyle.colOnPrimaryContainer
                }

                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: Translation.tr("No repositories tracked yet")
                    font.family: FileManagerStyle.fontTitle
                    font.pixelSize: 22
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDisplay
                    color: FileManagerStyle.colOnSurface
                }

                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: Translation.tr("Track any local folder to inspect commits, branches, staged changes, and GitHub pull requests right inside Files.")
                    font.pixelSize: 13
                    color: FileManagerStyle.colOnSurfaceVariant
                }

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 8
                    spacing: 10

                    RippleButtonWithIcon {
                        implicitHeight: 44
                        buttonRadius: 22
                        horizontalPadding: 20
                        colBackground: FileManagerStyle.colPrimary
                        colBackgroundHover: FileManagerStyle.colPrimaryHover
                        colText: FileManagerStyle.colOnPrimary
                        materialIcon: "add_link"
                        mainText: Translation.tr("Track a project")
                        onClicked: root.openRegister()
                    }

                    RippleButtonWithIcon {
                        visible: !root.identity.ghLoggedIn && String(root.identity.ghStatus || "").indexOf("not installed") < 0
                        implicitHeight: 44
                        buttonRadius: 22
                        horizontalPadding: 16
                        colBackground: FileManagerStyle.colSecondaryContainer
                        colBackgroundHover: FileManagerStyle.colSecondaryContainerHover
                        materialIcon: "terminal"
                        mainText: Translation.tr("Sign in with gh")
                        onClicked: {
                            FileManagerService.openInTerminal(FileManagerService.homeDir || "/home");
                            root.store.showToast(Translation.tr("Run `gh auth login` in the terminal, then reopen Repositories"), "terminal", "", null);
                        }
                    }
                }
            }
        }

        // ── RepoCard Grid ───────────────────────────────────────────────
        GridLayout {
            id: repoGrid
            visible: root.repos.length > 0
            Layout.fillWidth: true
            Layout.topMargin: 24
            columns: root.width < 660 ? 1 : 2
            uniformCellWidths: true
            columnSpacing: 12
            rowSpacing: 12

            Repeater {
                model: root.repos
                delegate: RippleButton {
                    id: card
                    required property var modelData

                    readonly property var r: modelData
                    readonly property var hue: FileManagerStyle.hueTokens(r.hue || "primary")
                    readonly property int up: GitService.aheadOf(r)
                    readonly property var weekly: r.weekly ?? [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
                    readonly property int maxW: {
                        let m = 1;
                        for (let i = 0; i < weekly.length; i++)
                            if (weekly[i] > m) m = weekly[i];
                        return m;
                    }
                    readonly property var lastCommit: (r.commits && r.commits.length > 0) ? r.commits[0] : null

                    Layout.fillWidth: true
                    implicitHeight: 248
                    buttonRadius: 28
                    Layout.preferredWidth: 1
                    padding: 0
                    colBackground: FileManagerStyle.colSurfaceContainer
                    colBackgroundHover: FileManagerStyle.colSurfaceHigh
                    onClicked: root.store.repoSel = card.r.id

                    contentItem: ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 20
                        spacing: 0

                        // Top row
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            MaterialShapeWrappedMaterialSymbol {
                                shape: root.shapeForName(card.r.shape || "clover4")
                                text: card.r.visibility === "private" ? "lock" : "book_2"
                                iconSize: 21
                                padding: 10
                                color: card.hue.container
                                colSymbol: card.hue.onContainer
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1

                                StyledText {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: card.r.name
                                    font.pixelSize: 17
                                    font.weight: Font.Bold
                                    font.variableAxes: FileManagerStyle.axesRound
                                    color: FileManagerStyle.colOnSurface
                                }

                                RowLayout {
                                    spacing: 4
                                    StyledText {
                                        text: String(card.r.visibility || "local")
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        color: FileManagerStyle.colSubtext
                                    }
                                    StyledText {
                                        visible: Number(card.r.stars || 0) > 0
                                        text: "·"
                                        font.pixelSize: 12
                                        color: FileManagerStyle.colSubtext
                                    }
                                    MaterialSymbol {
                                        visible: Number(card.r.stars || 0) > 0
                                        text: "star"
                                        iconSize: 12
                                        color: FileManagerStyle.colSubtext
                                    }
                                    StyledText {
                                        visible: Number(card.r.stars || 0) > 0
                                        text: String(card.r.stars || 0)
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        color: FileManagerStyle.colSubtext
                                    }
                                }
                            }

                            Rectangle {
                                visible: card.r.ci === "passing" || card.r.ci === "failing" || card.r.ci === "running"
                                implicitWidth: 10
                                implicitHeight: 10
                                radius: 5
                                color: card.r.ci === "passing" ? FileManagerStyle.colTertiary
                                     : card.r.ci === "failing" ? FileManagerStyle.colError
                                     : FileManagerStyle.colAmber
                            }
                        }

                        // Description
                        StyledText {
                            Layout.fillWidth: true
                            Layout.topMargin: 10
                            maximumLineCount: 2
                            wrapMode: Text.WordWrap
                            elide: Text.ElideRight
                            text: card.r.desc || card.r.folder
                            font.pixelSize: 12
                            color: FileManagerStyle.colOnSurfaceVariant
                        }

                        // Branch & status pills
                        Flow {
                            Layout.fillWidth: true
                            Layout.topMargin: 10
                            spacing: 6

                            Rectangle {
                                implicitHeight: 24
                                implicitWidth: brRow.implicitWidth + 16
                                radius: 12
                                color: FileManagerStyle.colSurfaceHighest
                                RowLayout {
                                    id: brRow
                                    anchors.centerIn: parent
                                    spacing: 4
                                    MaterialSymbol { text: "account_tree"; iconSize: 13; color: FileManagerStyle.colOnSurface }
                                    StyledText {
                                        text: card.r.branch || "main"
                                        font.pixelSize: 12
                                        font.weight: Font.Bold
                                        font.variableAxes: FileManagerStyle.axesCondensed
                                        color: FileManagerStyle.colOnSurface
                                    }
                                }
                            }

                            Rectangle {
                                visible: card.up > 0
                                implicitHeight: 24
                                implicitWidth: upLbl.implicitWidth + 16
                                radius: 12
                                color: FileManagerStyle.colTertiaryContainer
                                StyledText {
                                    id: upLbl
                                    anchors.centerIn: parent
                                    text: `↑${card.up}`
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    color: FileManagerStyle.colOnTertiaryContainer
                                }
                            }

                            Rectangle {
                                visible: Number(card.r.behind || 0) > 0
                                implicitHeight: 24
                                implicitWidth: behLbl.implicitWidth + 16
                                radius: 12
                                color: FileManagerStyle.colAmberContainer
                                StyledText {
                                    id: behLbl
                                    anchors.centerIn: parent
                                    text: `↓${card.r.behind}`
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    color: FileManagerStyle.colOnAmberContainer
                                }
                            }

                            StyledText {
                                visible: (card.r.changes ?? []).length > 0
                                height: 24
                                verticalAlignment: Text.AlignVCenter
                                text: `● ${(card.r.changes ?? []).length} ${Translation.tr("changed")}`
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: FileManagerStyle.colAmber
                            }
                        }

                        Item { Layout.fillHeight: true }

                        // 12-week commit sparkline
                        RowLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: 12
                            implicitHeight: 34
                            spacing: 4

                            Repeater {
                                model: card.weekly
                                delegate: Item {
                                    id: wkSlot
                                    required property int modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true

                                    HoverHandler { id: wkHover }

                                    Rectangle {
                                        anchors.bottom: parent.bottom
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: 8
                                        height: 6 + (wkSlot.modelData / card.maxW) * 28
                                        radius: 4
                                        color: wkSlot.index === card.weekly.length - 1
                                            ? card.hue.accent
                                            : Qt.rgba(FileManagerStyle.colOnSurface.r, FileManagerStyle.colOnSurface.g, FileManagerStyle.colOnSurface.b, wkHover.hovered ? 0.35 : 0.14)
                                    }

                                    StyledToolTip {
                                        requireOverlay: false
                                        extraVisibleCondition: wkHover.hovered
                                        text: {
                                            const weeksAgo = (card.weekly.length - 1) - wkSlot.index;
                                            const when = weeksAgo === 0 ? Translation.tr("This week") : Translation.tr("%1w ago").arg(weeksAgo);
                                            return `${wkSlot.modelData} ${wkSlot.modelData === 1 ? Translation.tr("commit") : Translation.tr("commits")} · ${when}`;
                                        }
                                    }
                                }
                            }
                        }

                        // Language bar
                        RowLayout {
                            visible: (card.r.langs ?? []).length > 0
                            Layout.fillWidth: true
                            Layout.topMargin: 10
                            Layout.minimumHeight: 6
                            Layout.maximumHeight: 6
                            implicitHeight: 6
                            spacing: 2

                            Repeater {
                                model: card.r.langs ?? []
                                delegate: Rectangle {
                                    id: langSeg
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: Math.max(4, Number(modelData.pct || 1))
                                    Layout.fillHeight: true
                                    radius: 3
                                    color: modelData.color || FileManagerStyle.colPrimary

                                    HoverHandler { id: langHover }
                                    StyledToolTip {
                                        requireOverlay: false
                                        extraVisibleCondition: langHover.hovered
                                        text: `${langSeg.modelData.name} · ${langSeg.modelData.pct}%`
                                    }
                                }
                            }
                        }

                        // Latest commit
                        RowLayout {
                            visible: !!card.lastCommit
                            Layout.fillWidth: true
                            Layout.topMargin: 8
                            spacing: 6

                            RepoAvatar {
                                author: card.lastCommit?.author ?? ""
                                size: 18
                            }

                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: card.lastCommit?.msg ?? ""
                                font.pixelSize: 12
                                color: FileManagerStyle.colSubtext
                            }

                            StyledText {
                                text: `· ${root.fmtAgoMin(card.lastCommit?.when ?? 0)}`
                                font.pixelSize: 12
                                color: FileManagerStyle.colSubtext
                            }
                        }
                    }
                }
            }

            // Dashed "Track a project" card
            RippleButton {
                id: addCard
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: 248
                buttonRadius: 28
                padding: 0
                colBackground: "transparent"
                colBackgroundHover: Qt.rgba(FileManagerStyle.colOnSurface.r, FileManagerStyle.colOnSurface.g, FileManagerStyle.colOnSurface.b, 0.04)
                onClicked: root.openRegister()

                DashedBorder {
                    anchors.fill: parent
                    radius: 28
                    borderWidth: 2
                    color: Qt.rgba(FileManagerStyle.colOutline.r, FileManagerStyle.colOutline.g, FileManagerStyle.colOutline.b, 0.5)
                }

                contentItem: Item {
                    anchors.fill: parent
                    ColumnLayout {
                        anchors.centerIn: parent
                        width: Math.min(parent.width - 32, 240)
                        spacing: 10

                        MaterialShapeWrappedMaterialSymbol {
                            Layout.alignment: Qt.AlignHCenter
                            shape: MaterialShape.Shape.Clover4Leaf
                            text: "add"
                            iconSize: 30
                            padding: 17
                            color: FileManagerStyle.colSecondaryContainer
                            colSymbol: FileManagerStyle.colOnSecondaryContainer
                            rotation: addCard.hovered ? 45 : 0
                            Behavior on rotation {
                                enabled: !FileManagerStyle.reducedMotion
                                NumberAnimation { duration: 450; easing.type: Easing.OutCubic }
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: Translation.tr("Track a project")
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesRound
                            color: FileManagerStyle.colOnSurface
                        }

                        StyledText {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: Translation.tr("Pick any folder — Files runs git init or links the existing repository.")
                            font.pixelSize: 12
                            color: FileManagerStyle.colOnSurfaceVariant
                        }
                    }
                }
            }
        }

        // ── Latest commits feed ─────────────────────────────────────────
        RowLayout {
            visible: root.latestFeed.length > 0
            Layout.fillWidth: true
            Layout.topMargin: 32
            Layout.bottomMargin: 8
            Layout.leftMargin: 4
            spacing: 8

            StyledText {
                text: Translation.tr("Latest commits")
                font.family: FileManagerStyle.fontTitle
                font.pixelSize: 22
                font.weight: Font.Bold
                font.variableAxes: FileManagerStyle.axesDisplay
                color: FileManagerStyle.colOnSurface
            }

            StyledText {
                text: Translation.tr("across all projects")
                font.pixelSize: 12
                color: FileManagerStyle.colSubtext
            }
        }

        ColumnLayout {
            visible: root.latestFeed.length > 0
            Layout.fillWidth: true
            spacing: 2

            Repeater {
                model: root.latestFeed
                delegate: RippleButton {
                    id: feedRow
                    required property var modelData
                    readonly property var hue: FileManagerStyle.hueTokens(modelData.r.hue || "primary")

                    Layout.fillWidth: true
                    implicitHeight: 52
                    buttonRadius: 18
                    padding: 0
                    colBackground: "transparent"
                    colBackgroundHover: Qt.rgba(FileManagerStyle.colOnSurface.r, FileManagerStyle.colOnSurface.g, FileManagerStyle.colOnSurface.b, 0.05)
                    onClicked: root.store.repoSel = feedRow.modelData.r.id

                    contentItem: RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 12

                        RepoAvatar {
                            author: feedRow.modelData.c.author || ""
                            size: 30
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: feedRow.modelData.c.msg || ""
                                font.pixelSize: 14
                                font.weight: Font.DemiBold
                                color: FileManagerStyle.colOnSurface
                            }

                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: `${feedRow.modelData.c.author} · ${root.fmtAgoMin(feedRow.modelData.c.when)} · ${feedRow.modelData.c.branch}`
                                font.pixelSize: 12
                                color: FileManagerStyle.colSubtext
                            }
                        }

                        Rectangle {
                            implicitHeight: 24
                            implicitWidth: rName.implicitWidth + 20
                            radius: 12
                            color: feedRow.hue.container
                            StyledText {
                                id: rName
                                anchors.centerIn: parent
                                text: feedRow.modelData.r.name
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: feedRow.hue.onContainer
                            }
                        }

                        Rectangle {
                            implicitHeight: 24
                            implicitWidth: hLbl.implicitWidth + 16
                            radius: 8
                            color: FileManagerStyle.colSurfaceHighest
                            StyledText {
                                id: hLbl
                                anchors.centerIn: parent
                                text: feedRow.modelData.c.hash
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesCondensed
                                color: FileManagerStyle.colOnSurfaceVariant
                            }
                        }
                    }
                }
            }
        }
    }
}
