pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.colors

/**
 * One home workspace: which apps, which workspace, and in which Modes. Like the shortcut editor,
 * nothing is written until Save: a home with no app yet, or half a screen choice, would already
 * move windows. The draft lives in WorkspaceHomes, so it survives the app picker replacing this
 * page's content.
 */
Item {
    id: subPageRoot
    anchors.fill: parent

    signal goBack
    property bool showBackButton: false
    property alias activeSubPage: subPageOverlay.activeSubPage

    readonly property var draft: WorkspaceHomes.draft
    readonly property bool isNew: WorkspaceHomes.editIndex < 0
    readonly property var place: WorkspaceHomes.placeOf(subPageRoot.draft)
    readonly property var monitors: Array.from(HyprlandData.monitors ?? [])
    readonly property bool modesOn: (Config.options.modes?.enable ?? false) && Modes.modes.length > 0

    function save() {
        WorkspaceHomes.saveDraft();
        subPageRoot.goBack();
    }

    function toggleMode(id: string) {
        const modes = subPageRoot.draft.modes ?? [];
        WorkspaceHomes.setDraft("modes", modes.includes(id) ? modes.filter(m => m !== id) : modes.concat([id]));
    }

    // The picker hands its choice to WorkspaceHomes while this flag is up; a picker left without
    // a choice must not hand the next one (for a window rule) to a home.
    Component.onDestruction: WorkspaceHomes.pickingApp = false

    ContentPage {
        id: page
        anchors.fill: parent
        forceWidth: false
        opacity: subPageOverlay.slideProgress

        RowLayout {
            visible: subPageRoot.showBackButton
            Layout.fillWidth: true
            spacing: 12

            RippleButton {
                implicitWidth: implicitHeight
                implicitHeight: 40
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colSecondaryContainer
                colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                colRipple: Appearance.colors.colSecondaryContainerActive
                onClicked: subPageRoot.goBack()

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "arrow_back"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnSecondaryContainer
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    text: subPageRoot.isNew ? Translation.tr("New home") : Translation.tr("Edit home")
                    font.pixelSize: Appearance.font.pixelSize.large
                    font.family: Appearance.font.family.title
                    color: Appearance.colors.colOnLayer0
                }
                StyledText {
                    Layout.fillWidth: true
                    text: (subPageRoot.draft.apps ?? []).length === 0 ? Translation.tr("Pick the apps first")
                        : [Translation.tr("Workspace %1").arg(subPageRoot.place.workspace)]
                            .concat(subPageRoot.place.monitor !== "" ? [Translation.tr("On %1").arg(subPageRoot.place.monitor)] : [])
                            .concat([WorkspaceHomes.homeLabel(subPageRoot.draft)]).join(" · ")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                    elide: Text.ElideRight
                }
            }

            RippleButton {
                visible: !subPageRoot.isNew
                implicitWidth: implicitHeight
                implicitHeight: 40
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colErrorContainer
                colBackgroundHover: Appearance.colors.colErrorContainerHover
                colRipple: Appearance.colors.colErrorContainerActive
                onClicked: {
                    WorkspaceHomes.deleteEdited();
                    subPageRoot.goBack();
                }

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "delete"
                    iconSize: Appearance.font.pixelSize.large
                    color: Appearance.colors.colOnErrorContainer
                }
                StyledToolTip {
                    text: Translation.tr("Delete this home")
                }
            }

            RippleButton {
                implicitHeight: 40
                implicitWidth: saveLabel.implicitWidth + 32
                enabled: (subPageRoot.draft.apps ?? []).length > 0
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colPrimary
                colBackgroundHover: Appearance.colors.colPrimaryHover
                colRipple: Appearance.colors.colPrimaryActive
                onClicked: subPageRoot.save()

                StyledText {
                    id: saveLabel
                    anchors.centerIn: parent
                    text: Translation.tr("Save")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnPrimary
                    opacity: parent.enabled ? 1 : 0.4
                }
            }
        }

        // ── The apps ──────────────────────────────────────────────────────────
        ContentSection {
            title: Translation.tr("Apps")
            icon: "apps"

            Flow {
                Layout.fillWidth: true
                spacing: 8

                Repeater {
                    model: subPageRoot.draft.apps ?? []

                    delegate: RippleButton {
                        id: appChip
                        required property var modelData

                        implicitHeight: 36
                        implicitWidth: appChipRow.implicitWidth + 24
                        buttonRadius: height / 2
                        colBackground: Appearance.colors.colSecondaryContainer
                        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                        colRipple: Appearance.colors.colSecondaryContainerActive
                        onClicked: WorkspaceHomes.removeDraftApp(appChip.modelData.windowClass)

                        contentItem: Item {
                            RowLayout {
                                id: appChipRow
                                anchors.centerIn: parent
                                spacing: 8

                                IconImage {
                                    implicitSize: 20
                                    source: Quickshell.iconPath(appChip.modelData.icon || appChip.modelData.windowClass,
                                        "application-x-executable")
                                }
                                StyledText {
                                    text: appChip.modelData.name || appChip.modelData.windowClass
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: Appearance.colors.colOnSecondaryContainer
                                }
                                MaterialSymbol {
                                    text: "close"
                                    iconSize: Appearance.font.pixelSize.normal
                                    color: Appearance.colors.colOnSecondaryContainer
                                }
                            }
                        }
                        StyledToolTip {
                            text: Translation.tr("Window class: %1").arg(appChip.modelData.windowClass)
                        }
                    }
                }

                ColorsChip {
                    symbol: "add"
                    label: Translation.tr("Add an app")
                    onClicked: {
                        WorkspaceHomes.pickingApp = true;
                        subPageRoot.activeSubPage = Qt.resolvedUrl("../hyprland/HyprAppPickerPage.qml");
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: Translation.tr("Every window of these apps opens there. Whatever else is on that workspace moves up one when the first of them opens.")
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
        }

        // ── The workspace ─────────────────────────────────────────────────────
        ContentSection {
            title: Translation.tr("Workspace")
            icon: "workspaces"

            ConfigSpinBox {
                icon: "tag"
                text: Config.options.bar.workspaces.useWorkspaceMap
                    ? Translation.tr("Workspace, counted on its screen") : Translation.tr("Workspace")
                from: 1
                to: 99
                value: subPageRoot.draft.slot ?? 1
                onValueChanged: {
                    if (value !== (subPageRoot.draft.slot ?? 1))
                        WorkspaceHomes.setDraft("slot", value);
                }
            }

            ContentSubsection {
                title: Translation.tr("Screen")

                ConfigSelectionArray {
                    currentValue: subPageRoot.draft.screen ?? ""
                    onSelected: newValue => WorkspaceHomes.setDraft("screen", newValue)
                    options: {
                        const out = [{ "displayName": Translation.tr("Any screen"), "icon": "select_all", "value": "" }];
                        for (const m of subPageRoot.monitors)
                            out.push({ "displayName": m.name, "icon": "monitor", "value": m.name });
                        const screen = subPageRoot.draft.screen ?? "";
                        // A screen picked earlier stays listed while it is unplugged.
                        if (screen !== "" && !subPageRoot.monitors.some(m => m.name === screen))
                            out.push({ "displayName": Translation.tr("%1 (not connected)").arg(screen),
                                "icon": "desktop_access_disabled", "value": screen });
                        return out;
                    }
                }
            }
        }

        // ── The Modes ─────────────────────────────────────────────────────────
        ContentSection {
            visible: subPageRoot.modesOn
            title: Translation.tr("Only in these Modes")
            icon: "tune"

            Flow {
                Layout.fillWidth: true
                spacing: 8

                Repeater {
                    model: subPageRoot.modesOn ? Modes.modes : []

                    delegate: ColorsChip {
                        id: modeChip
                        required property var modelData
                        symbol: modeChip.modelData.icon ?? ""
                        label: modeChip.modelData.name ?? modeChip.modelData.id
                        chosen: (subPageRoot.draft.modes ?? []).includes(modeChip.modelData.id)
                        onClicked: subPageRoot.toggleMode(modeChip.modelData.id)
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: (subPageRoot.draft.modes ?? []).length === 0
                    ? Translation.tr("None picked: the home applies whatever Mode is on.")
                    : Translation.tr("Outside these Modes the apps open wherever they normally would.")
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
        }
    }

    ConfigSubPageHost {
        id: subPageOverlay
        anchors.fill: parent
        z: 10
    }
}
