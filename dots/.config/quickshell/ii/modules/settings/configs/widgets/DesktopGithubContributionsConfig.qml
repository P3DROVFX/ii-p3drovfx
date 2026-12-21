pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.background.widgets.productivity
import qs.modules.settings.configs.widgets

/*
 * Settings page for the GitHub Contributions desktop widgets:
 *   - GitHub Contributions (2x1, horizontal)
 *   - GitHub Contributions (1x2, vertical)
 *
 * Includes live previews, color palette switcher (classic GitHub green vs
 * Material You shades from colSecondaryContainer to colPrimary), display
 * toggles, per-widget size sliders, and a built-in step-by-step connection guide.
 */
ContentPage {
    id: root
    forceWidth: false

    signal goBack

    readonly property var widgets: Config.options.background.widgets
    readonly property var shared: Config.options.background.widgets.github_contributions
    readonly property var previewPalette: GithubContributions.paletteColors(
        GithubContributions.colorMode,
        Appearance.colors.colSurfaceContainerHighest
    )

    Component.onCompleted: GithubContributions.hold()
    Component.onDestruction: GithubContributions.release()

    WidgetPageHeader {
        title: Translation.tr("GitHub Contributions Options")
        onBack: root.goBack()
    }

    // ── Live preview: [ 1x2 ][ 2x1             ]
    //                  [     ][ Account Status  ]
    WidgetPreviewStage {
        columns: 3
        rows: 2

        WidgetPreviewSlot {
            rowSpan: 2
            GithubContributionsTallWidget {
                anchors.centerIn: parent
                isPreview: true
                scale: parent.height / Math.max(1, implicitHeight)
            }
        }

        WidgetPreviewSlot {
            column: 1
            columnSpan: 2
            GithubContributionsWideWidget {
                anchors.centerIn: parent
                isPreview: true
                scale: parent.width / Math.max(1, implicitWidth)
            }
        }

        // Connection status summary tile
        WidgetPreviewSlot {
            column: 1
            row: 1
            columnSpan: 2

            Rectangle {
                anchors.fill: parent
                radius: Appearance.rounding.large
                color: Appearance.colors.colLayer2

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 22
                    spacing: 18

                    MaterialShapeWrappedMaterialSymbol {
                        Layout.alignment: Qt.AlignVCenter
                        text: GithubContributions.ghAuthenticated ? "verified_user"
                            : (GithubContributions.available ? "history" : "link_off")
                        iconSize: 30
                        padding: 16
                        shape: MaterialShape.Shape.Cookie9Sided
                        color: GithubContributions.ghAuthenticated
                            ? Appearance.colors.colPrimaryContainer
                            : Appearance.colors.colSecondaryContainer
                        colSymbol: GithubContributions.ghAuthenticated
                            ? Appearance.colors.colOnPrimaryContainer
                            : Appearance.colors.colOnSecondaryContainer
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 3

                        StyledText {
                            text: GithubContributions.ghAuthenticated
                                ? Translation.tr("Connected via GitHub CLI")
                                : (GithubContributions.source === "cache"
                                    ? Translation.tr("Showing cached calendar")
                                    : (GithubContributions.source === "git-local"
                                        ? Translation.tr("Local Git fallback")
                                        : Translation.tr("Not connected")))
                            color: Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.small
                        }

                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: GithubContributions.login.length > 0
                                ? `@${GithubContributions.login}`
                                : Translation.tr("GitHub account")
                            color: Appearance.colors.colOnLayer2
                            font.family: Appearance.font.family.title
                            font.pixelSize: Appearance.font.pixelSize.huge + 4
                            font.variableAxes: Appearance.font.variableAxes.titleRounded
                        }

                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: GithubContributions.available
                                ? Translation.tr("%1 contributions · %2d longest streak")
                                    .arg(GithubContributions.total.toLocaleString())
                                    .arg(GithubContributions.longestStreak)
                                : Translation.tr("Follow the connection guide below to sync your calendar")
                            color: Appearance.colors.colSubtext
                            font.pixelSize: Appearance.font.pixelSize.smaller
                        }
                    }
                }
            }
        }
    }

    // ── Appearance & Colors ──────────────────────────────────────────────
    ContentSection {
        title: Translation.tr("Appearance & Colors")
        icon: "palette"

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            ContentSubsectionLabel {
                text: Translation.tr("Heatmap color palette")
            }

            ConfigSelectionArray {
                currentValue: root.shared.colorMode ?? "github"
                onSelected: newValue => {
                    root.shared.colorMode = newValue;
                }
                options: [
                    {
                        displayName: Translation.tr("GitHub Green"),
                        icon: "eco",
                        value: "github"
                    },
                    {
                        displayName: Translation.tr("Theme Shades"),
                        icon: "palette",
                        value: "theme"
                    }
                ]
            }

            // Live 5-level swatch preview
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: swatchRow.implicitHeight + 20
                radius: Appearance.rounding.normal
                color: Appearance.colors.colLayer2

                RowLayout {
                    id: swatchRow
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10

                    StyledText {
                        Layout.fillWidth: true
                        text: (root.shared.colorMode ?? "github") === "theme"
                            ? Translation.tr("Uses live Material You shades from colSecondaryContainer to colPrimary.")
                            : Translation.tr("Uses the classic GitHub contribution green scale.")
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnSurfaceVariant
                        wrapMode: Text.Wrap
                    }

                    Row {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 4

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("Less")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }

                        Repeater {
                            model: root.previewPalette
                            delegate: Rectangle {
                                required property color modelData
                                anchors.verticalCenter: parent.verticalCenter
                                width: 16
                                height: 16
                                radius: 4
                                color: modelData
                            }
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Translation.tr("More")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: Appearance.colors.colSubtext
                        }
                    }
                }
            }

            ConfigSwitch {
                buttonIcon: "local_fire_department"
                text: Translation.tr("Show streak stats")
                checked: root.shared.showStats ?? true
                onCheckedChanged: root.shared.showStats = checked
                StyledToolTip {
                    text: Translation.tr("Show current and longest contribution streak pills.")
                }
            }

            ConfigSwitch {
                buttonIcon: "gradient"
                text: Translation.tr("Show Less / More legend")
                checked: root.shared.showLegend ?? true
                onCheckedChanged: root.shared.showLegend = checked
                StyledToolTip {
                    text: Translation.tr("Display the intensity legend at the bottom of the widget.")
                }
            }

            ConfigSwitch {
                buttonIcon: "calendar_view_month"
                text: Translation.tr("Show month labels")
                checked: root.shared.showLabels ?? true
                onCheckedChanged: root.shared.showLabels = checked
                StyledToolTip {
                    text: Translation.tr("Display month names beside the contribution grid.")
                }
            }

            ConfigSwitch {
                buttonIcon: "today"
                text: Translation.tr("Highlight today")
                checked: root.shared.highlightToday ?? true
                onCheckedChanged: root.shared.highlightToday = checked
                StyledToolTip {
                    text: Translation.tr("Draw a subtle ring around today's square on the heatmap.")
                }
            }
        }
    }

    // ── 2x1 Horizontal Widget ────────────────────────────────────────────
    ContentSection {
        title: Translation.tr("GitHub Contributions (2x1)")
        icon: "view_week"

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            WidgetPlacementNote { widgetId: "github_contributions_2x1" }
            WidgetSizeSlider { options: root.widgets.github_contributions_2x1 }
        }
    }

    // ── 1x2 Vertical Widget ──────────────────────────────────────────────
    ContentSection {
        title: Translation.tr("GitHub Contributions (1x2)")
        icon: "view_agenda"

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4

            WidgetPlacementNote { widgetId: "github_contributions_1x2" }
            WidgetSizeSlider { options: root.widgets.github_contributions_1x2 }
        }
    }

    // ── How to Connect ───────────────────────────────────────────────────
    ContentSection {
        title: Translation.tr("How to Connect")
        icon: "link"

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 10

            // Live status + action buttons
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                MaterialSymbol {
                    text: GithubContributions.ghAuthenticated ? "check_circle" : "info"
                    iconSize: 18
                    color: GithubContributions.ghAuthenticated
                        ? Appearance.colors.colPrimary
                        : Appearance.colors.colOnSurfaceVariant
                }

                StyledText {
                    Layout.fillWidth: true
                    text: GithubContributions.ghAuthenticated
                        ? Translation.tr("Signed in to GitHub as %1. Calendar refreshes every 30 minutes.").arg(GithubContributions.login)
                        : (GithubContributions.ghInstalled
                            ? Translation.tr("GitHub CLI (gh) is installed, but not signed in yet.")
                            : Translation.tr("GitHub CLI (gh) was not found. Install and sign in to sync your contribution graph."))
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnSurfaceVariant
                    wrapMode: Text.Wrap
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                RippleButtonWithIcon {
                    materialIcon: "terminal"
                    mainText: GithubContributions.waitingOnTerminal
                        ? Translation.tr("Waiting for terminal…")
                        : (GithubContributions.ghAuthenticated
                            ? Translation.tr("Reconnect in terminal")
                            : (GithubContributions.ghInstalled
                                ? Translation.tr("Sign in from terminal")
                                : Translation.tr("Install gh and sign in")))
                    enabled: !GithubContributions.waitingOnTerminal
                    colBackground: Appearance.colors.colSecondaryContainer
                    colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                    colRipple: Appearance.colors.colSecondaryContainerActive
                    onClicked: GithubContributions.connectInTerminal()
                }

                RippleButtonWithIcon {
                    materialIcon: "refresh"
                    mainText: GithubContributions.loading
                        ? Translation.tr("Refreshing…")
                        : Translation.tr("Refresh now")
                    enabled: !GithubContributions.loading
                    colBackground: Appearance.colors.colSurfaceContainerHigh
                    colBackgroundHover: Appearance.colors.colSurfaceContainerHighest
                    colRipple: Appearance.colors.colSecondaryContainerActive
                    onClicked: GithubContributions.refresh(true)
                }

                Item { Layout.fillWidth: true }
            }

            // Step-by-step guide cards
            Repeater {
                model: [
                    {
                        step: "1",
                        title: Translation.tr("Install GitHub CLI (gh)"),
                        body: Translation.tr("Install the official GitHub CLI with your package manager, or click \"Install gh and sign in\" above."),
                        cmd: "sudo pacman -S github-cli"
                    },
                    {
                        step: "2",
                        title: Translation.tr("Authenticate your GitHub account"),
                        body: Translation.tr("Run the login command below in a terminal, select GitHub.com → HTTPS, and finish signing in via browser or one-time code."),
                        cmd: "gh auth login"
                    },
                    {
                        step: "3",
                        title: Translation.tr("Refresh and place your widgets"),
                        body: Translation.tr("Click \"Refresh now\" above. Your last year's contributions are shared with the File Manager home card and cached locally for offline viewing."),
                        cmd: ""
                    }
                ]

                delegate: Rectangle {
                    id: stepCard
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: stepLayout.implicitHeight + 20
                    radius: Appearance.rounding.normal
                    color: Appearance.colors.colLayer2

                    RowLayout {
                        id: stepLayout
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 12

                        Rectangle {
                            Layout.alignment: Qt.AlignTop
                            width: 24
                            height: 24
                            radius: 12
                            color: Appearance.colors.colPrimaryContainer

                            StyledText {
                                anchors.centerIn: parent
                                text: String(stepCard.modelData.step)
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                font.weight: Font.Bold
                                color: Appearance.colors.colOnPrimaryContainer
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            StyledText {
                                Layout.fillWidth: true
                                text: String(stepCard.modelData.title)
                                font.pixelSize: Appearance.font.pixelSize.normal
                                font.weight: Font.DemiBold
                                color: Appearance.colors.colOnLayer2
                                wrapMode: Text.Wrap
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: String(stepCard.modelData.body)
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colOnSurfaceVariant
                                wrapMode: Text.Wrap
                            }

                            Rectangle {
                                visible: String(stepCard.modelData.cmd).length > 0
                                Layout.fillWidth: true
                                implicitHeight: cmdRow.implicitHeight + 10
                                radius: Appearance.rounding.small
                                color: Appearance.colors.colLayer1

                                RowLayout {
                                    id: cmdRow
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 6
                                    anchors.topMargin: 5
                                    anchors.bottomMargin: 5
                                    spacing: 6

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: String(stepCard.modelData.cmd)
                                        font.family: Appearance.font.family.monospace
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        color: Appearance.colors.colOnSurface
                                        elide: Text.ElideRight
                                    }

                                    RippleButton {
                                        implicitWidth: 26
                                        implicitHeight: 26
                                        buttonRadius: Appearance.rounding.full
                                        colBackground: "transparent"
                                        colBackgroundHover: Appearance.colors.colLayer2Hover
                                        onClicked: Quickshell.clipboardText = String(stepCard.modelData.cmd)
                                        contentItem: MaterialSymbol {
                                            anchors.centerIn: parent
                                            text: "content_copy"
                                            iconSize: 15
                                            color: Appearance.colors.colOnSurfaceVariant
                                        }
                                        StyledToolTip {
                                            text: Translation.tr("Copy command")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ── Shared Visual Options ────────────────────────────────────────────
    ContentSection {
        title: Translation.tr("Shared")
        icon: "tune"

        DesktopWidgetVisualOptions {
            Layout.fillWidth: true
        }
    }
}
