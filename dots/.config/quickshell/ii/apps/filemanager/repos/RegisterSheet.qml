pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Animated 400px "Track a project" side sheet matching Expressive File Manager's Repos.tsx:RegisterSheet.
 */
Rectangle {
    id: root

    required property var store
    signal closeRequested()

    property string selectedFolder: ""
    property bool selectedHasGit: false
    property string repoName: ""
    property string defaultBranch: "main"
    property string gitignoreTemplate: "Node"
    property bool isPrivate: false
    property bool addReadme: true
    property bool createOnGitHub: false
    property bool submitting: false

    readonly property string slug: repoName.trim().replace(/\s+/g, "-").toLowerCase()
    readonly property string ghUser: GitService.identity?.ghUser || GitService.identity?.userName || "user"
    readonly property string remotePreview: `github.com/${ghUser}/${slug}`

    radius: 28
    color: FileManagerStyle.colSurfaceHigh
    clip: true

    Component.onCompleted: {
        GitService.loadCandidates(root.store?.trackedRepos ?? [], (list) => {
            if (list && list.length > 0 && !root.selectedFolder) {
                root.pickCandidate(list[0]);
            }
        });
    }

    function pickCandidate(c): void {
        if (!c) return;
        root.selectedFolder = String(c.path || "");
        root.selectedHasGit = !!c.hasGit;
        const clean = String(c.name || "").replace(/\s+/g, "-").toLowerCase();
        root.repoName = clean;
        if (clean.indexOf("ml") >= 0 || clean.indexOf("python") >= 0)
            root.gitignoreTemplate = "Python";
    }
    function _applyPickedFolder(rawPath: string): void {
        const cleanPath = String(rawPath || "").trim().replace(/^file:\/\//, "");
        if (!cleanPath) return;
        const name = cleanPath.replace(/\/+$/, "").split("/").pop() || "project";
        root.selectedFolder = cleanPath;
        root.selectedHasGit = false;
        root.repoName = name.replace(/\s+/g, "-").toLowerCase();
    }

    property var _folderDialogObj: null

    function openFolderPicker(): void {
        // Lazy-load QtQuick.Dialogs so missing qt6-dialogs plugins never break ReposView compilation.
        if (!root._folderDialogObj) {
            try {
                root._folderDialogObj = Qt.createQmlObject(
                    'import QtQuick.Dialogs; FolderDialog {}',
                    root,
                    "RegisterSheetFolderDialog"
                );
                root._folderDialogObj.title = Translation.tr("Select a project folder");
                root._folderDialogObj.accepted.connect(() => {
                    root._applyPickedFolder(String(root._folderDialogObj.selectedFolder || ""));
                });
            } catch (_e) {
                root._folderDialogObj = null;
            }
        }
        if (root._folderDialogObj) {
            root._folderDialogObj.open();
            return;
        }
        if (!fallbackPickerProc.running) {
            fallbackPickerProc._buf = "";
            fallbackPickerProc.running = true;
        }
    }

    Process {
        id: fallbackPickerProc
        property string _buf: ""
        command: [
            "sh", "-c",
            "if command -v zenity >/dev/null 2>&1; then zenity --file-selection --directory --title='Select a project folder'; " +
            "elif command -v kdialog >/dev/null 2>&1; then kdialog --getexistingdirectory \"$HOME\"; fi"
        ]
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => { fallbackPickerProc._buf += data; }
        }
        onExited: (code, _status) => {
            if (code === 0 && fallbackPickerProc._buf.trim().length > 0)
                root._applyPickedFolder(fallbackPickerProc._buf.trim());
        }
    }

    function submit(): void {
        if (!root.selectedFolder || !root.slug || root.submitting)
            return;
        root.submitting = true;
        GitService.registerRepo({
            folder: root.selectedFolder,
            name: root.slug,
            branch: root.defaultBranch,
            visibility: root.isPrivate ? "private" : "public",
            readme: root.addReadme,
            push: root.createOnGitHub,
            ignore: root.gitignoreTemplate
        }, (res) => {
            root.submitting = false;
            if (res && res.ok) {
                const path = String(res.path || root.selectedFolder);
                const cur = (root.store.trackedRepos ?? []).slice();
                if (cur.indexOf(path) < 0) {
                    cur.push(path);
                    root.store.trackedRepos = cur;
                    if (root.store.savePrefs) root.store.savePrefs();
                }
                GitService.refresh(cur);
                root.store.repoSel = path;
                if (res.warning)
                    root.store.showToast(String(res.warning), "warning", "", null);
                else
                    root.store.showToast(Translation.tr("Tracking %1").arg(root.slug), "commit", "", null);
                root.closeRequested();
            } else {
                root.store.showToast(String(res?.error || Translation.tr("Failed to track project")), "error", "", null);
            }
        });
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // Header
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: 20
            Layout.rightMargin: 16
            Layout.topMargin: 20
            Layout.bottomMargin: 12
            spacing: 8

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                StyledText {
                    text: "GIT · GITHUB"
                    font.pixelSize: 10
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesCaption
                    color: FileManagerStyle.colOnSurfaceVariant
                }
                StyledText {
                    text: Translation.tr("Track a project")
                    font.family: FileManagerStyle.fontTitle
                    font.pixelSize: 24
                    font.weight: Font.Bold
                    font.variableAxes: FileManagerStyle.axesDisplay
                    color: FileManagerStyle.colOnSurface
                }
            }

            Item { Layout.fillWidth: true }

            RippleButton {
                implicitWidth: 38; implicitHeight: 38; buttonRadius: 19; padding: 0
                colBackground: "transparent"; colBackgroundHover: FileManagerStyle.colLayer2Hover
                onClicked: root.closeRequested()
                contentItem: MaterialSymbol { anchors.centerIn: parent; text: "close"; iconSize: 20; color: FileManagerStyle.colOnSurface }
                StyledToolTip { requireOverlay: false; text: Translation.tr("Close") }
            }
        }

        // Scrollable form body
        ClippingRectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            radius: 18
            color: "transparent"

            StyledFlickable {
                anchors.fill: parent
                contentWidth: width
                contentHeight: formCol.implicitHeight + 24
                clip: true

                ColumnLayout {
                    id: formCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: 4
                    anchors.rightMargin: 4
                    spacing: 8

                StyledText {
                    Layout.leftMargin: 4
                    text: Translation.tr("Folder")
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: FileManagerStyle.colOnSurface
                }

                Rectangle {
                    visible: (GitService.candidates ?? []).length === 0
                    Layout.fillWidth: true
                    implicitHeight: 54
                    radius: 16
                    color: FileManagerStyle.colSurfaceHighest
                    StyledText {
                        anchors.centerIn: parent
                        text: Translation.tr("Every project folder is already tracked.")
                        font.pixelSize: 13
                        color: FileManagerStyle.colSubtext
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4

                    Repeater {
                        model: GitService.candidates ?? []
                        delegate: RippleButton {
                            id: candBtn
                            required property var modelData
                            readonly property bool isOn: root.selectedFolder === modelData.path
                            readonly property var hue: FileManagerStyle.hueTokens(modelData.hue || "primary")
                            readonly property color fg: isOn ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurface

                            Layout.fillWidth: true
                            implicitHeight: 56
                            buttonRadius: 16
                            padding: 0
                            colBackground: isOn ? FileManagerStyle.colSecondaryContainer : FileManagerStyle.colSurfaceHighest
                            colBackgroundHover: isOn ? FileManagerStyle.colSecondaryContainerHover : FileManagerStyle.colLayer2Hover
                            onClicked: root.pickCandidate(candBtn.modelData)

                            contentItem: RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 10

                                Rectangle {
                                    implicitWidth: 36; implicitHeight: 36
                                    radius: candBtn.isOn ? 18 : 12
                                    color: candBtn.hue.container
                                    MaterialSymbol { anchors.centerIn: parent; text: "folder"; iconSize: 19; color: candBtn.hue.onContainer }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    StyledText {
                                        Layout.fillWidth: true; elide: Text.ElideRight
                                        text: candBtn.modelData.name
                                        font.pixelSize: 14; font.weight: Font.Bold
                                        color: candBtn.fg
                                    }
                                    StyledText {
                                        Layout.fillWidth: true; elide: Text.ElideMiddle
                                        text: candBtn.modelData.path
                                        font.pixelSize: 11; opacity: 0.75
                                        font.variableAxes: FileManagerStyle.axesCondensed
                                        color: candBtn.fg
                                    }
                                }

                                Rectangle {
                                    visible: !!candBtn.modelData.hasGit
                                    implicitHeight: 20; implicitWidth: gLbl.implicitWidth + 14; radius: 10
                                    color: FileManagerStyle.colTertiaryContainer
                                    StyledText {
                                        id: gLbl; anchors.centerIn: parent; text: ".git"
                                        font.pixelSize: 10; font.weight: Font.Bold
                                        color: FileManagerStyle.colOnTertiaryContainer
                                    }
                                }

                                MaterialSymbol {
                                    visible: candBtn.isOn
                                    text: "check_circle"
                                    iconSize: 20
                                    color: candBtn.fg
                                }
                            }
                        }
                    }
                }

                // Status notice
                RowLayout {
                    visible: root.selectedFolder.length > 0
                    Layout.fillWidth: true
                    Layout.leftMargin: 8
                    Layout.rightMargin: 8
                    spacing: 8
                    MaterialSymbol {
                        text: root.selectedHasGit ? "link" : "auto_awesome"
                        iconSize: 16
                        color: FileManagerStyle.colTertiary
                    }
                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: root.selectedHasGit
                            ? Translation.tr("Existing repository found — Files will link it.")
                            : Translation.tr("No repository yet — Files will run git init here.")
                        font.pixelSize: 12
                        color: FileManagerStyle.colOnSurfaceVariant
                    }
                }

                // Repository section
                StyledText {
                    Layout.topMargin: 8
                    Layout.leftMargin: 4
                    text: Translation.tr("Repository")
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: FileManagerStyle.colOnSurface
                }

                // Name row
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 60
                    radius: 16
                    color: FileManagerStyle.colSurfaceHighest
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 12
                        MaterialShapeWrappedMaterialSymbol {
                            shape: MaterialShape.Shape.Clover4Leaf
                            text: "badge"; iconSize: 18; padding: 9
                            color: FileManagerStyle.colPrimaryContainer
                            colSymbol: FileManagerStyle.colOnPrimaryContainer
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            StyledText { text: Translation.tr("Name"); font.pixelSize: 11; font.weight: Font.Bold; color: FileManagerStyle.colOnSurfaceVariant }
                            StyledTextInput {
                                Layout.fillWidth: true
                                text: root.repoName
                                onTextChanged: root.repoName = text
                                font.pixelSize: 14
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesCondensed
                            }
                        }
                    }
                }

                // Remote preview row
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 60
                    radius: 16
                    color: FileManagerStyle.colSurfaceHighest
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 12
                        MaterialShapeWrappedMaterialSymbol {
                            shape: MaterialShape.Shape.Pentagon
                            text: "link"; iconSize: 18; padding: 9
                            color: FileManagerStyle.colPrimaryContainer
                            colSymbol: FileManagerStyle.colOnPrimaryContainer
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            StyledText { text: Translation.tr("Remote"); font.pixelSize: 11; font.weight: Font.Bold; color: FileManagerStyle.colOnSurfaceVariant }
                            StyledText {
                                Layout.fillWidth: true; elide: Text.ElideRight
                                text: root.remotePreview
                                font.pixelSize: 14; font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesCondensed
                                color: FileManagerStyle.colOnSurface
                            }
                        }
                    }
                }

                // Default branch chips
                StyledText {
                    Layout.topMargin: 8
                    Layout.leftMargin: 4
                    text: Translation.tr("Default branch")
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: FileManagerStyle.colOnSurface
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: ["main", "master", "develop"]
                        delegate: M3EChip {
                            required property string modelData
                            label: modelData
                            selected: root.defaultBranch === modelData
                            onClicked: root.defaultBranch = modelData
                        }
                    }
                }

                // .gitignore template chips
                StyledText {
                    Layout.topMargin: 8
                    Layout.leftMargin: 4
                    text: Translation.tr(".gitignore template")
                    font.pixelSize: 12
                    font.weight: Font.Bold
                    color: FileManagerStyle.colOnSurface
                }

                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: ["None", "Node", "Python", "Android"]
                        delegate: M3EChip {
                            required property string modelData
                            label: modelData
                            selected: root.gitignoreTemplate === modelData
                            onClicked: root.gitignoreTemplate = modelData
                        }
                    }
                }

                // Toggle rows
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 8
                    spacing: 4

                    Repeater {
                        model: [
                            { k: "priv", icon: "lock", label: Translation.tr("Private repository"), sub: Translation.tr("Only you and collaborators can see it"), on: root.isPrivate },
                            { k: "readme", icon: "description", label: Translation.tr("Add README.md"), sub: Translation.tr("Generated from the folder name"), on: root.addReadme },
                            { k: "push", icon: "cloud_upload", label: Translation.tr("Create on GitHub"), sub: Translation.tr("Publish after the initial commit"), on: root.createOnGitHub }
                        ]
                        delegate: RippleButton {
                            id: togRow
                            required property var modelData
                            readonly property bool isOn: !!modelData.on
                            readonly property color fg: isOn ? FileManagerStyle.colOnSecondaryContainer : FileManagerStyle.colOnSurface

                            Layout.fillWidth: true
                            implicitHeight: 60
                            buttonRadius: 16
                            padding: 0
                            colBackground: isOn ? FileManagerStyle.colSecondaryContainer : FileManagerStyle.colSurfaceHighest
                            colBackgroundHover: isOn ? FileManagerStyle.colSecondaryContainerHover : FileManagerStyle.colLayer2Hover
                            onClicked: {
                                if (togRow.modelData.k === "priv") root.isPrivate = !root.isPrivate;
                                else if (togRow.modelData.k === "readme") root.addReadme = !root.addReadme;
                                else if (togRow.modelData.k === "push") root.createOnGitHub = !root.createOnGitHub;
                            }

                            contentItem: RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 12
                                spacing: 12

                                MaterialShapeWrappedMaterialSymbol {
                                    shape: togRow.isOn ? MaterialShape.Shape.Sunny : MaterialShape.Shape.Cookie6Sided
                                    text: togRow.modelData.icon
                                    iconSize: 18
                                    padding: 9
                                    color: togRow.isOn ? FileManagerStyle.colTertiaryContainer : FileManagerStyle.colSurfaceBright
                                    colSymbol: togRow.isOn ? FileManagerStyle.colOnTertiaryContainer : FileManagerStyle.colOnSurface
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    StyledText { text: togRow.modelData.label; font.pixelSize: 14; font.weight: Font.Bold; color: togRow.fg }
                                    StyledText { text: togRow.modelData.sub; font.pixelSize: 12; opacity: 0.75; color: togRow.fg }
                                }

                                StyledSwitch {
                                    checked: togRow.isOn
                                    onClicked: togRow.clicked()
                                }
                            }
                        }
                    }
                }
                }
            }
        }

        // Footer
        ColumnLayout {
            Layout.fillWidth: true
            Layout.margins: 16
            Layout.topMargin: 8
            spacing: 8

            RippleButton {
                Layout.fillWidth: true
                implicitHeight: 42
                buttonRadius: 21
                padding: 0
                colBackground: FileManagerStyle.colSurfaceHighest
                colBackgroundHover: FileManagerStyle.colLayer2Hover
                onClicked: root.openFolderPicker()

                contentItem: Item {
                    anchors.fill: parent
                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 8
                        MaterialSymbol {
                            text: "folder_open"
                            iconSize: 18
                            color: FileManagerStyle.colOnSurface
                        }
                        StyledText {
                            text: Translation.tr("Browse another folder…")
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: FileManagerStyle.colOnSurface
                        }
                    }
                }
            }
            RippleButton {
                Layout.fillWidth: true
                implicitHeight: 42
                buttonRadius: 21
                padding: 0
                colBackground: "transparent"
                colBackgroundHover: FileManagerStyle.colLayer2Hover
                onClicked: root.closeRequested()

                DashedBorder {
                    anchors.fill: parent
                    radius: 21
                    borderWidth: 2
                    color: FileManagerStyle.colOutline
                }

                contentItem: Item {
                    anchors.fill: parent
                    StyledText {
                        anchors.centerIn: parent
                        text: Translation.tr("Cancel")
                        font.pixelSize: 14
                        font.weight: Font.Bold
                        color: FileManagerStyle.colOnSurface
                    }
                }
            }

            RippleButton {
                Layout.fillWidth: true
                enabled: root.selectedFolder.length > 0 && root.slug.length > 0 && !root.submitting
                opacity: enabled ? 1.0 : 0.4
                implicitHeight: 48
                buttonRadius: 24
                padding: 0
                colBackground: FileManagerStyle.colPrimary
                colBackgroundHover: FileManagerStyle.colPrimaryHover
                onClicked: root.submit()

                contentItem: Item {
                    anchors.fill: parent
                    RowLayout {
                        anchors.centerIn: parent
                        spacing: 8
                        MaterialSymbol {
                            text: "commit"
                            iconSize: 20
                            color: FileManagerStyle.colOnPrimary
                        }
                        StyledText {
                            text: `${Translation.tr("Track")} ${root.slug || Translation.tr("project")}`
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesRound
                            color: FileManagerStyle.colOnPrimary
                        }
                    }
                }
            }
        }
    }
}
