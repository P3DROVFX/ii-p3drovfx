pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.services.ai
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * The llama.cpp model page: what is running on the local server, plus a
 * curated list of GGUF families.
 *
 * llama-server does not pull models; a model is loaded by starting the
 * server with it. So this page surfaces the models that are already running
 * — with their context size — and lets the user pick one in a single tap.
 */
Item {
    id: root

    signal backRequested

    property bool active: false
    property bool showHeader: true
    property bool fillAvailableHeight: false
    readonly property bool modelCatalogueCanRefresh: true
    property string query: ""

    function refreshModelCatalogue() {
        LlamaCppCatalog.refreshRunningModels();
    }

    readonly property real rowGap: Appearance.rounding.unsharpenmore
    readonly property real maxListHeight: 520
    readonly property real actionExtent: Math.round(Appearance.font.pixelSize.huge * 2)

    implicitHeight: pageColumn.implicitHeight
    height: root.fillAvailableHeight && parent ? parent.height : implicitHeight

    function modelMatches(model, needle: string): bool {
        if (needle.length === 0)
            return true;
        return String(model.title ?? "").toLowerCase().includes(needle)
            || String(model.name ?? "").toLowerCase().includes(needle)
            || String(model.description ?? "").toLowerCase().includes(needle)
            || String(model.category ?? "").toLowerCase().includes(needle);
    }

    /**
     * Running models first (each with its own catalog entry), then the
     * curated families that are not already running.
     */
    readonly property var visibleModels: {
        const needle = root.query.trim().toLowerCase();
        const seen = {};
        const source = [];
        const running = LlamaCppCatalog.runningModels;
        const runningIds = Object.keys(running);
        for (let i = 0; i < runningIds.length; i++) {
            const def = running[runningIds[i]];
            seen[def.value] = true;
            source.push({
                name: def.value,
                title: def.title,
                description: def.description,
                category: Translation.tr("Running"),
                provider: Translation.tr("llama.cpp")
            });
        }
        for (let i = 0; i < LlamaCppCatalog.models.length; i++) {
            const family = LlamaCppCatalog.models[i];
            if (seen[family.name])
                continue;
            source.push(family);
        }
        return source.filter(model => root.modelMatches(model, needle));
    }

    function isRunning(modelName: string): bool {
        return !!LlamaCppCatalog.runningModels[modelName];
    }

    /** Selects a running local llama.cpp model, adding a catalog entry if needed. */
    function useModel(modelName: string) {
        const name = LlamaCppCatalog.normalizeModelName(modelName);
        if (name.length === 0 || !root.isRunning(name))
            return;
        if (!Ai.catalog.models["llamacpp:" + name]) {
            const existing = Config.options?.ai?.customModels ?? [];
            const kept = existing.filter(entry => !(String(entry?.provider ?? "") === "llamacpp"
                && String(entry?.value ?? entry?.model ?? entry?.name ?? "") === name));
            Config.options.ai.customModels = kept.concat([{
                provider: "llamacpp",
                value: name,
                title: LlamaCppCatalog.guessModelName(name),
                description: Translation.tr("Local llama.cpp model | %1").arg(name),
                homepage: "https://github.com/ggml-org/llama.cpp",
                endpoint: LlamaCppCatalog.defaultEndpoint + "/v1/chat/completions",
                api_format: "openai"
            }]);
        }
        Ai.setModel("llamacpp:" + name, false);
        root.backRequested();
    }

    onActiveChanged: {
        if (root.active)
            LlamaCppCatalog.refreshRunningModels();
    }

    Connections {
        target: LlamaCppCatalog

        function onRunningRefreshed() {
            Ai.refreshLlamaCppModels();
        }
    }

    ColumnLayout {
        id: pageColumn
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: root.fillAvailableHeight ? root.height : implicitHeight
        spacing: root.rowGap

        RowLayout {
            Layout.fillWidth: true
            visible: root.showHeader
            spacing: root.rowGap

            RippleButton {
                implicitWidth: root.actionExtent
                implicitHeight: root.actionExtent
                buttonRadius: Appearance.rounding.full
                colBackground: ColorUtils.transparentize(Appearance.colors.colLayer2, 1)
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colRipple: Appearance.colors.colLayer2Active
                onClicked: root.backRequested()

                Accessible.name: Translation.tr("Back to model providers")
                contentItem: MaterialSymbol {
                    text: "arrow_back"
                    iconSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnLayer1
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 1

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("llama.cpp models")
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.bold: true
                    color: Appearance.colors.colOnLayer1
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Models loaded on your local llama-server")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }
        }

        NoticeBox {
            Layout.fillWidth: true
            materialIcon: "info"
            text: Translation.tr("llama.cpp serves models that llama-server was started with — it does not pull them. Models already running are listed below; start llama-server with a GGUF to add more.")
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: root.actionExtent
            radius: Appearance.rounding.full
            color: Appearance.colors.colLayer2

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                cursorShape: Qt.IBeamCursor
                onClicked: searchInput.forceActiveFocus()
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Appearance.rounding.large
                anchors.rightMargin: Appearance.rounding.large
                spacing: root.rowGap

                MaterialSymbol {
                    text: "search"
                    fill: 1
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colSubtext
                }

                StyledTextInput {
                    id: searchInput
                    Layout.fillWidth: true
                    font.pixelSize: Appearance.font.pixelSize.normal
                    onTextChanged: root.query = text

                    Accessible.name: Translation.tr("Search local llama.cpp models")

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.NoButton
                        cursorShape: Qt.IBeamCursor
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: searchInput.text.length === 0
                        text: Translation.tr("Search models")
                        color: Appearance.colors.colSubtext
                        font: searchInput.font
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            visible: LlamaCppCatalog.runningLoading || LlamaCppCatalog.runningError.length > 0
            spacing: root.rowGap

            MaterialSymbol {
                text: LlamaCppCatalog.runningLoading ? "progress_activity" : "error"
                fill: 1
                iconSize: Appearance.font.pixelSize.normal
                color: LlamaCppCatalog.runningLoading ? Appearance.colors.colPrimary : Appearance.colors.colError
            }

            StyledText {
                Layout.fillWidth: true
                text: LlamaCppCatalog.runningLoading
                    ? Translation.tr("Checking the local llama-server…")
                    : LlamaCppCatalog.runningError
                color: LlamaCppCatalog.runningLoading ? Appearance.colors.colSubtext : Appearance.colors.colError
                wrapMode: Text.Wrap
                elide: Text.ElideRight
            }

            RippleButton {
                visible: !LlamaCppCatalog.runningLoading && LlamaCppCatalog.runningError.length > 0
                implicitWidth: root.actionExtent
                implicitHeight: root.actionExtent
                buttonRadius: Appearance.rounding.full
                colBackground: ColorUtils.transparentize(Appearance.colors.colLayer2, 1)
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colRipple: Appearance.colors.colLayer2Active
                onClicked: LlamaCppCatalog.refreshRunningModels()

                Accessible.name: Translation.tr("Retry llama-server detection")
                contentItem: MaterialSymbol {
                    text: "refresh"
                    iconSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnLayer1
                }
            }
        }

        StyledListView {
            id: modelList
            Layout.fillWidth: true
            Layout.fillHeight: root.fillAvailableHeight
            Layout.minimumHeight: root.fillAvailableHeight ? 0 : 96
            Layout.preferredHeight: root.fillAvailableHeight
                ? 0
                : Math.min(root.maxListHeight, Math.max(96, contentHeight))
            clip: true
            spacing: root.rowGap
            animatePopulate: false
            model: root.visibleModels

            delegate: RowLayout {
                id: modelRow
                required property var modelData

                width: modelList.width
                implicitHeight: root.actionExtent
                readonly property bool running: root.isRunning(modelRow.modelData.name)
                readonly property var runningEntry: LlamaCppCatalog.runningModels[modelRow.modelData.name] ?? null

                spacing: root.rowGap

                Rectangle {
                    Layout.fillWidth: true
                    Layout.minimumHeight: root.actionExtent
                    Layout.preferredHeight: root.actionExtent
                    Layout.maximumHeight: root.actionExtent
                    implicitHeight: root.actionExtent
                    radius: Appearance.rounding.large
                    color: Appearance.colors.colLayer2

                    ColumnLayout {
                        id: details
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: Appearance.rounding.large
                        anchors.rightMargin: Appearance.rounding.large
                        spacing: root.rowGap / 2

                        StyledText {
                            Layout.fillWidth: true
                            text: modelRow.modelData.title
                            font.pixelSize: Appearance.font.pixelSize.large
                            font.bold: true
                            elide: Text.ElideRight
                            color: Appearance.colors.colOnLayer1
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: {
                                const provider = modelRow.modelData.provider + " · " + modelRow.modelData.name;
                                if (!modelRow.running || !modelRow.runningEntry)
                                    return provider;
                                const ctx = Number(modelRow.runningEntry.contextWindow ?? 0);
                                return ctx > 0
                                    ? provider + " · " + Translation.tr("%1K context").arg(Math.round(ctx / 1000))
                                    : provider;
                            }
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colPrimary
                            elide: Text.ElideRight
                        }
                    }
                }

                RippleButton {
                    id: modelUseButton
                    implicitWidth: root.actionExtent
                    implicitHeight: root.actionExtent
                    Layout.alignment: Qt.AlignVCenter
                    buttonRadius: Appearance.rounding.full
                    enabled: modelRow.running
                    colBackground: enabled ? Appearance.colors.colPrimary : Appearance.colors.colLayer3
                    colBackgroundHover: enabled ? Appearance.colors.colPrimaryHover : Appearance.colors.colLayer3
                    colRipple: enabled ? Appearance.colors.colPrimaryActive : Appearance.colors.colLayer3Active
                    onClicked: root.useModel(modelRow.modelData.name)

                    Accessible.name: modelRow.running
                        ? Translation.tr("Use %1 on llama.cpp").arg(modelRow.modelData.title)
                        : Translation.tr("Use %1 on llama.cpp (starts llama-server with this GGUF first)").arg(modelRow.modelData.title)
                    contentItem: MaterialSymbol {
                        text: modelRow.running ? "check" : "play_arrow"
                        fill: 1
                        iconSize: Appearance.font.pixelSize.large
                        color: modelUseButton.enabled ? Appearance.colors.colOnPrimary : Appearance.colors.colSubtext
                    }
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.preferredHeight: 96
            visible: root.visibleModels.length === 0 && !LlamaCppCatalog.runningLoading
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.Wrap
            text: Translation.tr("No local llama.cpp model matches this search. Start llama-server with a GGUF file to add one.")
            color: Appearance.colors.colSubtext
        }
    }
}