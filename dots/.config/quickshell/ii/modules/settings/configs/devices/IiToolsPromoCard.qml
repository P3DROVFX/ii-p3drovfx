pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * Settings → Devices & Phone: the ii tools banner. A generated, palette-tinted
 * image carries the copy; the actions and pairing status sit below it.
 */
Item {
    id: card

    property bool active: false
    property bool connected: false
    property bool switchEnabled: true
    property string statusText: ""

    signal toggled(bool wantActive)
    signal configureRequested()

    readonly property string releaseUrl: "https://github.com/P3DROVFX/ii-tools/releases/latest"
    readonly property string repoUrl: "https://github.com/P3DROVFX/ii-tools"
    readonly property bool wide: width >= 860

    readonly property color colSurface: Appearance.colors.colPrimaryContainer

    // Banner art with the copy baked in, rendered in the live palette by
    // scripts/apps/render_iitools_banner.py; the repo PNG covers the first run.
    property int bannerRev: 0
    readonly property string bannerScript: `${FileUtils.trimFileProtocol(Directories.scriptPath)}/apps/render_iitools_banner.py`
    readonly property string generatedBannerPath: `${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/iitools-banner.png`
    readonly property string fallbackBannerPath: Quickshell.shellPath("assets/banners/iitools-banner.png")

    Timer {
        id: bannerDebounce
        interval: 350
        onTriggered: if (!bannerProc.running) bannerProc.running = true
    }

    Connections {
        target: Appearance.colors
        function onColPrimaryChanged() { bannerDebounce.restart(); }
    }

    Process {
        id: bannerProc
        running: true
        command: ["python3", card.bannerScript]
        onExited: (code, status) => {
            if (code === 0)
                card.bannerRev += 1;
        }
    }

    implicitHeight: cardCol.implicitHeight

    ColumnLayout {
        id: cardCol
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 12

        // ── Banner: the whole image opens Configure ──────────────────────
        ClippingRectangle {
            id: banner
            Layout.fillWidth: true
            implicitHeight: Math.round(width * 1000 / 1920)
            radius: Appearance.rounding.verylarge
            color: card.colSurface
            // The press moves the art with it, not just the ripple on top of it.
            scale: bannerPress.interactionScale

            Image {
                anchors.fill: parent
                source: `file://${card.generatedBannerPath}?r=${card.bannerRev}`
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                smooth: true
                mipmap: true
                onStatusChanged: {
                    if (status === Image.Error && source.toString().indexOf(card.fallbackBannerPath) < 0)
                        source = `file://${card.fallbackBannerPath}`;
                }
            }

            RippleButton {
                id: bannerPress
                anchors.fill: parent
                visualScale: 1 / interactionScale // the banner scales as a whole
                buttonRadius: banner.radius
                colBackground: "transparent"
                colBackgroundHover: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.08)
                colBackgroundActive: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.12)
                colRipple: ColorUtils.applyAlpha(Appearance.colors.colPrimary, 0.18)
                onClicked: card.configureRequested()
            }
        }

        // ── Actions + pairing status, outside the art so they stay live ──
        RowLayout {
            Layout.fillWidth: true
            spacing: 10

            RippleButtonWithIcon {
                implicitHeight: 48
                horizontalPadding: 20
                materialIcon: "download"
                mainText: card.wide ? Translation.tr("Download for Android") : Translation.tr("Download")
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colPrimary
                colBackgroundHover: Appearance.colors.colPrimaryHover
                colText: Appearance.colors.colOnPrimary
                onClicked: Qt.openUrlExternally(card.releaseUrl)
            }

            RippleButtonWithIcon {
                visible: card.wide
                implicitHeight: 48
                horizontalPadding: 20
                materialIcon: "devices"
                mainText: Translation.tr("iPhone and others: web app")
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colSecondaryContainer
                colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                colText: Appearance.colors.colOnSecondaryContainer
                onClicked: card.configureRequested()
            }

            RippleButtonWithIcon {
                implicitHeight: 48
                horizontalPadding: 20
                materialIcon: "code"
                mainText: Translation.tr("GitHub")
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colSecondaryContainer
                colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                colText: Appearance.colors.colOnSecondaryContainer
                onClicked: Qt.openUrlExternally(card.repoUrl)
            }

            Item { Layout.fillWidth: true }

            Rectangle {
                implicitWidth: statusRow.implicitWidth + 24
                implicitHeight: 34
                radius: Appearance.rounding.full
                color: card.connected
                    ? Appearance.colors.colPrimary
                    : (card.active ? Appearance.colors.colSurfaceContainerHighest : Appearance.colors.colLayer2)

                RowLayout {
                    id: statusRow
                    anchors.centerIn: parent
                    spacing: 7

                    Rectangle {
                        implicitWidth: 8
                        implicitHeight: 8
                        radius: 4
                        color: card.connected
                            ? Appearance.colors.colOnPrimary
                            : (card.active ? Appearance.colors.colPrimary : Appearance.colors.colSubtext)
                    }
                    StyledText {
                        text: card.statusText
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: card.connected ? Appearance.colors.colOnPrimary : Appearance.colors.colOnLayer2
                    }
                }
            }

            RippleButtonWithIcon {
                implicitHeight: 48
                horizontalPadding: 28
                materialIcon: card.active ? "tune" : "power_settings_new"
                mainText: card.active ? Translation.tr("Configure") : Translation.tr("Use ii tools")
                buttonRadius: Appearance.rounding.full
                colBackground: Appearance.colors.colLayer1
                colBackgroundHover: Appearance.colors.colLayer1Hover
                colText: Appearance.colors.colOnLayer1
                enabled: card.active || card.switchEnabled
                onClicked: {
                    if (card.active)
                        card.configureRequested();
                    else
                        card.toggled(true);
                }
            }
        }
    }
}
