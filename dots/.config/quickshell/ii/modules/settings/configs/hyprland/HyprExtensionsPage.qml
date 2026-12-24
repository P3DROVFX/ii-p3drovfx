pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.settings.configs.colors

/**
 * Settings -> Hyprland -> Extensions: third-party features kept outside the shell.
 *
 * One pane to add an extension, then a tile for each: on or off, its own settings page,
 * update and remove. The format is documented in .github/EXTENSIONS.md.
 */
HyprSubPage {
    id: page

    title: Translation.tr("Extensions")
    subtitle: Translation.tr("Features made by other people")

    readonly property var tileShapes: [MaterialShape.Shape.Cookie12Sided, MaterialShape.Shape.Flower,
        MaterialShape.Shape.SoftBurst, MaterialShape.Shape.Clover4Leaf]
    readonly property bool installing: ExtensionManager.busy && ExtensionManager.busyId === ""

    Component.onCompleted: ExtensionManager.discover()

    headerActions: HyprPill {
        materialIcon: "menu_book"
        mainText: page.wide ? Translation.tr("Create an extension") : Translation.tr("Create")
        onClicked: Qt.openUrlExternally("https://github.com/P3DROVFX/ii-p3drovfx/blob/dev/.github/EXTENSIONS.md")
    }

    function install() {
        const source = sourceField.text.trim();
        if (source === "" || ExtensionManager.busy)
            return;
        ExtensionManager.install(source);
        sourceField.text = "";
    }

    HyprPane {
        symbol: "extension"
        shape: sourceField.editing ? MaterialShape.Shape.Sunny : MaterialShape.Shape.Cookie9Sided
        title: Translation.tr("Add an extension")
        subtitle: page.installing ? Translation.tr("Installing…") : Translation.tr("It stays off until you turn it on")

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            HyprSearchField {
                id: sourceField
                color: sourceField.editing ? Appearance.colors.colSurfaceContainerHighestHover : Appearance.colors.colSurfaceContainerHighest
                symbol: /^[~\/]/.test(sourceField.text) ? "folder" : "link"
                placeholderText: page.wide ? Translation.tr("GitHub URL, user/repo or folder path") : Translation.tr("URL or folder")
                onAccepted: page.install()
            }

            HyprPill {
                implicitHeight: sourceField.implicitHeight
                horizontalPadding: 24
                prominent: true
                enabled: !ExtensionManager.busy && sourceField.text.trim() !== ""
                materialIcon: "download"
                mainText: Translation.tr("Install")
                onClicked: page.install()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            MaterialSymbol {
                Layout.alignment: Qt.AlignTop
                text: "shield"
                iconSize: 20
                color: Appearance.colors.colOnSurfaceVariant
            }
            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Extensions run other people's code with your permissions. Only turn on the ones whose source you trust.")
                wrapMode: Text.WordWrap
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colOnSurfaceVariant
            }
        }
    }

    // On its own, so its corners do not join the pane above as if they were one group.
    ColumnLayout {
        Layout.fillWidth: true
        visible: ExtensionManager.lastError !== ""

        NoticeBox {
            Layout.fillWidth: true
            materialIcon: "error"
            text: ExtensionManager.lastError
        }
    }

    GridLayout {
        id: tiles
        Layout.fillWidth: true
        visible: ExtensionManager.ids.length > 0
        columns: page.wide ? 2 : 1
        columnSpacing: 12
        rowSpacing: 12
        uniformCellWidths: true

        Repeater {
            model: ExtensionManager.ids
            delegate: ExtensionTile {}
        }
    }

    M3EEmptyState {
        Layout.fillWidth: false
        Layout.alignment: Qt.AlignHCenter
        Layout.topMargin: 36
        visible: ExtensionManager.ready && ExtensionManager.ids.length === 0 && ExtensionManager.available.length === 0
        icon: "extension"
        title: Translation.tr("No extensions yet")
        subtitle: Translation.tr("Hyprland plugins and other features live in their own repositories. Paste one above to add it.")
    }

    AppSettingsSection {
        Layout.topMargin: 12
        visible: ExtensionManager.available.length > 0
        title: Translation.tr("Discover")
        symbol: "explore"
        description: Translation.tr("From GitHub, where anyone can publish. The verified ones were reviewed by the ii maintainer.")

        GridLayout {
            id: discoverTiles
            Layout.fillWidth: true
            columns: page.wide ? 2 : 1
            columnSpacing: 12
            rowSpacing: 12
            uniformCellWidths: true

            Repeater {
                model: ExtensionManager.available
                delegate: DiscoverTile {}
            }
        }
    }

    /// Something to install. Clicking it opens the source, which is what there is to look at.
    component DiscoverTile: ColorsFeatureTile {
        id: offer

        required property var modelData
        required property int index

        Layout.fillWidth: true
        Layout.preferredWidth: 1
        Layout.columnSpan: offer.index === 0 && ExtensionManager.available.length % 2 === 1 ? discoverTiles.columns : 1
        implicitHeight: 200

        symbol: offer.modelData.icon
        shapeOff: offer.engaged ? MaterialShape.Shape.Cookie12Sided : MaterialShape.Shape.Cookie7Sided
        title: offer.modelData.name
        summary: offer.modelData.description
        showSwitch: false
        onToggled: Qt.openUrlExternally(`https://github.com/${offer.modelData.repo}`)

        MaterialSymbol {
            visible: offer.modelData.verified
            text: "verified"
            fill: 1
            iconSize: 20
            color: Appearance.colors.colPrimary

            HoverHandler {
                id: verifiedHover
            }
            StyledToolTip {
                extraVisibleCondition: verifiedHover.hovered
                text: Translation.tr("Verified")
            }
        }
        StyledText {
            Layout.fillWidth: true
            text: [offer.modelData.repo.split("/")[0], offer.modelData.stars > 0 ? `★ ${offer.modelData.stars}` : ""]
                .filter(part => part).join(" · ")
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.DemiBold
            color: offer.colContent
        }
        HyprPill {
            implicitHeight: 36
            prominent: true
            enabled: !ExtensionManager.busy
            materialIcon: "download"
            mainText: page.installing && ExtensionManager.busySource === offer.modelData.repo
                ? Translation.tr("Installing…") : Translation.tr("Install")
            onClicked: ExtensionManager.install(offer.modelData.repo)
        }
    }

    component ExtensionTile: ColorsFeatureTile {
        id: tile

        required property string modelData
        required property int index

        readonly property var entry: ExtensionManager.installed[tile.modelData] ?? ({ manifest: {} })
        readonly property var manifest: tile.entry.manifest
        readonly property string problem: ExtensionManager.handles[tile.modelData]?.error ?? ""
        readonly property bool working: ExtensionManager.busyId === tile.modelData

        Layout.fillWidth: true
        Layout.preferredWidth: 1
        // The first one takes the whole row when the rest would leave a hole at the end.
        Layout.columnSpan: tile.index === 0 && ExtensionManager.ids.length % 2 === 1 ? tiles.columns : 1
        implicitHeight: 200
        enabled: !ExtensionManager.busy

        symbol: tile.manifest.icon ?? "extension"
        shapeOn: page.tileShapes[tile.index % page.tileShapes.length]
        title: tile.manifest.name ?? tile.modelData
        summary: tile.working ? Translation.tr("Working…")
            : tile.problem !== "" ? Translation.tr("Could not start. Details are in the shell log.")
            : (tile.manifest.description ?? "")
        checked: tile.entry.enabled ?? false
        configurable: tile.checked && !!tile.manifest.settings
        onToggled: value => ExtensionManager.setEnabled(tile.modelData, value)
        onConfigureRequested: {
            ExtensionManager.openId = tile.modelData;
            HyprNavigation.open(page, Qt.resolvedUrl("HyprExtensionSettingsPage.qml"));
        }

        StyledText {
            Layout.fillWidth: true
            text: [tile.manifest.author, tile.manifest.version, tile.entry.isLocal ? Translation.tr("Local folder") : (tile.entry.commit ?? "").slice(0, 7)]
                .filter(part => part).join(" · ")
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.DemiBold
            color: tile.colContent

            HoverHandler {
                id: originHover
            }
            StyledToolTip {
                extraVisibleCondition: originHover.hovered
                text: tile.entry.repoUrl || (tile.entry.path ?? "")
            }
        }
        TileAction {
            symbol: "refresh"
            label: tile.entry.isLocal ? Translation.tr("Reload") : Translation.tr("Update")
            colContent: tile.colContent
            onClicked: ExtensionManager.update(tile.modelData)
        }
        TileAction {
            symbol: "delete"
            label: Translation.tr("Remove")
            colContent: Appearance.colors.colOnErrorContainer
            colBackground: Appearance.colors.colErrorContainer
            colBackgroundHover: Appearance.colors.colErrorContainerHover
            colRipple: Appearance.colors.colErrorContainerActive
            onClicked: ExtensionManager.uninstall(tile.modelData)
        }
    }

    component TileAction: RippleButton {
        id: action

        property string symbol: ""
        property string label: ""
        property color colContent: Appearance.colors.colOnLayer1

        implicitWidth: 36
        implicitHeight: 36
        buttonRadius: height / 2
        buttonRadiusPressed: Appearance.rounding.small
        colBackground: ColorUtils.applyAlpha(action.colContent, 0.1)
        colBackgroundHover: ColorUtils.applyAlpha(action.colContent, 0.18)
        colRipple: ColorUtils.applyAlpha(action.colContent, 0.26)
        Accessible.name: action.label

        contentItem: MaterialSymbol {
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: action.symbol
            iconSize: 20
            color: action.colContent
        }

        StyledToolTip {
            text: action.label
        }
    }
}
