pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services

/**
 * Penultimate Welcome page: Shell Apps.
 *
 * Calm, compact M3E surface hierarchy (per docs/design/material3-expressive.md):
 * - No nested cards, no rainbow accent cycling across neighbours.
 * - Single surface ladder (`colLayer1` off -> `colLayer2` on) with one coherent
 *   primary accent family for active icon shapes and switches, and neutral
 *   `colSecondaryContainer` pills for Open actions.
 */
Item {
    id: root

    property bool nextButtonHovered: false
    readonly property string skipLabel: Translation.tr("Skip")

    readonly property bool modesAvailable: ["ii", "waffle"].includes(PanelFamily.current)
    readonly property string fmGeneratedLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-filemanager.png`
    readonly property string fmFallbackLogo: `file://${Quickshell.shellPath("assets/icons/ii-filemanager.svg")}`
    readonly property string galleryGeneratedLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-gallery.png`
    readonly property string galleryFallbackLogo: `file://${Quickshell.shellPath("assets/icons/ii-gallery.svg")}`
    readonly property string videoGeneratedLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-video.png`
    readonly property string videoFallbackLogo: `file://${Quickshell.shellPath("assets/icons/ii-video.svg")}`
    readonly property string notesGeneratedLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-notes.png`
    readonly property string notesFallbackLogo: `file://${Quickshell.shellPath("assets/icons/ii-notes.svg")}`
    readonly property string clockGeneratedLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-clock.png`
    readonly property string clockFallbackLogo: `file://${Quickshell.shellPath("assets/icons/ii-clock.svg")}`
    readonly property string emailGeneratedLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-email.png`
    readonly property string emailFallbackLogo: `file://${Quickshell.shellPath("assets/icons/ii-email.svg")}`
    readonly property string calendarGeneratedLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-calendar.png`
    readonly property string calendarFallbackLogo: `file://${Quickshell.shellPath("assets/icons/ii-calendar.svg")}`
    readonly property string cameraGeneratedLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-camera.png`
    readonly property string musicGeneratedLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-music.png`
    readonly property string cameraFallbackLogo: `file://${Quickshell.shellPath("assets/icons/ii-camera.svg")}`
    readonly property string musicFallbackLogo: `file://${Quickshell.shellPath("assets/icons/ii-music.svg")}`

    readonly property var appEntries: {
        const list = [
            {
                id: "filemanager",
                title: Translation.tr("File Manager"),
                summary: Translation.tr("Tabs, dual panes, smart folders & Git"),
                symbol: "folder_open",
                customLogo: root.fmGeneratedLogo,
                customLogoFallback: root.fmFallbackLogo,
                shape: MaterialShape.Shape.Sunny,
                enabled: Config.options.fileManagerApp?.enable ?? true,
                canOpen: true
            },
            {
                id: "notes",
                title: Translation.tr("Notes"),
                summary: Translation.tr("Markdown notes, drawings & backup"),
                symbol: "note_stack",
                customLogo: root.notesGeneratedLogo,
                customLogoFallback: root.notesFallbackLogo,
                shape: MaterialShape.Shape.Cookie9Sided,
                enabled: Config.options.notes?.enable ?? true,
                canOpen: true
            },
            {
                id: "clock",
                title: Translation.tr("Clock"),
                summary: Translation.tr("Alarms, world clock, timers & pomodoro"),
                symbol: "alarm",
                customLogo: root.clockGeneratedLogo,
                customLogoFallback: root.clockFallbackLogo,
                shape: MaterialShape.Shape.Cookie7Sided,
                enabled: Config.options.clockApp?.enable ?? true,
                canOpen: true
            },
            {
                id: "gallery",
                title: Translation.tr("Gallery"),
                summary: Translation.tr("Photos, albums & ii-tools phone gallery"),
                symbol: "photo_library",
                customLogo: root.galleryGeneratedLogo,
                customLogoFallback: root.galleryFallbackLogo,
                shape: MaterialShape.Shape.Clover4Leaf,
                enabled: Config.options.galleryApp?.enable ?? true,
                canOpen: true
            },
            {
                id: "video",
                title: Translation.tr("Video"),
                summary: Translation.tr("Standalone video player with subtitles, tracks & hardware decoding"),
                symbol: "movie",
                customLogo: root.videoGeneratedLogo,
                customLogoFallback: root.videoFallbackLogo,
                shape: MaterialShape.Shape.Cookie7Sided,
                enabled: Config.options.videoApp?.enable ?? true,
                canOpen: true
            },
            {
                id: "camera",
                title: Translation.tr("Camera"),
                summary: Translation.tr("V4L2 camera: photos & video with audio"),
                symbol: "photo_camera",
                customLogo: root.cameraGeneratedLogo,
                customLogoFallback: root.cameraFallbackLogo,
                shape: MaterialShape.Shape.Cookie4Sided,
                enabled: Config.options.cameraApp?.enable ?? true,
                canOpen: true
            },
            {
                id: "music",
                title: Translation.tr("Music"),
                summary: Translation.tr("Listen to YouTube Music, browse your library and play your playlists."),
                symbol: "music_note",
                customLogo: root.musicGeneratedLogo,
                customLogoFallback: root.musicFallbackLogo,
                shape: MaterialShape.Shape.Flower,
                enabled: Config.options.musicApp?.enable ?? true,
                canOpen: true
            },
            {
                id: "email",
                title: Translation.tr("Email"),
                summary: Translation.tr("Standalone Gmail client"),
                symbol: "mail",
                customLogo: root.emailGeneratedLogo,
                customLogoFallback: root.emailFallbackLogo,
                shape: MaterialShape.Shape.Flower,
                enabled: Config.options.emailApp?.enable ?? true,
                canOpen: true
            },
            {
                id: "calendar",
                title: Translation.tr("Calendar"),
                summary: Translation.tr("Synced schedules and events"),
                symbol: "calendar_month",
                customLogo: root.calendarGeneratedLogo,
                customLogoFallback: root.calendarFallbackLogo,
                shape: MaterialShape.Shape.Cookie12Sided,
                enabled: Config.options.calendarApp?.enable ?? true,
                canOpen: true
            },
            {
                id: "easyeffects",
                title: Translation.tr("EasyEffects"),
                summary: EasyEffects.available
                    ? Translation.tr("Audio presets & effect chains")
                    : Translation.tr("EasyEffects isn't installed"),
                symbol: "graphic_eq",
                customLogo: "",
                customLogoFallback: "",
                shape: MaterialShape.Shape.SoftBurst,
                enabled: Config.options.easyEffects?.appEnable ?? true,
                canOpen: EasyEffects.available
            },
            {
                id: "livedraw",
                title: Translation.tr("Live Draw"),
                summary: Translation.tr("Annotate over any workspace"),
                symbol: "draw",
                customLogo: "",
                customLogoFallback: "",
                shape: MaterialShape.Shape.Cookie6Sided,
                enabled: Config.options.liveDraw?.enable ?? true,
                canOpen: true
            },
            {
                id: "usage",
                title: Translation.tr("App usage"),
                summary: Translation.tr("Screen time, network & battery stats"),
                symbol: "bar_chart",
                customLogo: "",
                customLogoFallback: "",
                shape: MaterialShape.Shape.Gem,
                enabled: Config.options.appStats?.overlayEnabled ?? true,
                canOpen: true
            }
        ];
        if (root.modesAvailable) {
            list.push({
                id: "modes",
                title: Translation.tr("Modes & Routines"),
                summary: Translation.tr("Automatic focus & gaming modes"),
                symbol: "tune",
                customLogo: "",
                customLogoFallback: "",
                shape: MaterialShape.Shape.Cookie4Sided,
                enabled: Config.options.modes?.overlayEnabled ?? true,
                canOpen: true
            });
        }
        return list.map(entry => {
            const url = Config.appIconUrl(entry.id === "easyeffects" ? "easyEffects" : entry.id);
            return url ? Object.assign(entry, { customLogo: url }) : entry;
        });
    }

    readonly property int enabledCount: root.appEntries.filter(a => a.enabled).length
    readonly property int totalCount: root.appEntries.length

    function setAppEnabled(id: string, value: bool): void {
        if (!Config.ready)
            return;
        if (id === "filemanager" && Config.options.fileManagerApp) {
            Config.options.fileManagerApp.enable = value;
        } else if (id === "notes" && Config.options.notes) {
            Config.options.notes.enable = value;
        } else if (id === "clock" && Config.options.clockApp) {
            Config.options.clockApp.enable = value;
        } else if (id === "gallery" && Config.options.galleryApp) {
            Config.options.galleryApp.enable = value;
        } else if (id === "video" && Config.options.videoApp) {
            Config.options.videoApp.enable = value;
        } else if (id === "music" && Config.options.musicApp) {
            Config.options.musicApp.enable = value;
        } else if (id === "camera" && Config.options.cameraApp) {
            Config.options.cameraApp.enable = value;
        } else if (id === "email" && Config.options.emailApp) {
            Config.options.emailApp.enable = value;
        } else if (id === "calendar" && Config.options.calendarApp) {
            Config.options.calendarApp.enable = value;
        } else if (id === "easyeffects" && Config.options.easyEffects) {
            Config.options.easyEffects.appEnable = value;
        } else if (id === "livedraw" && Config.options.liveDraw) {
            if (!value) {
                LiveDraw.close();
                LiveDraw.clearAll();
            }
            Config.options.liveDraw.enable = value;
        } else if (id === "usage" && Config.options.appStats) {
            Config.options.appStats.overlayEnabled = value;
        } else if (id === "modes" && Config.options.modes) {
            Config.options.modes.overlayEnabled = value;
        }
    }

    function setAllAppsEnabled(value: bool): void {
        const list = root.appEntries;
        for (let i = 0; i < list.length; i++)
            root.setAppEnabled(list[i].id, value);
    }

    function openApp(id: string): void {
        if (id === "filemanager")
            GlobalStates.openFileManagerApp("");
        else if (id === "notes")
            GlobalStates.openNotes();
        else if (id === "clock")
            GlobalStates.openClockApp("");
        else if (id === "gallery")
            GlobalStates.openGalleryApp("");
        else if (id === "video")
            GlobalStates.openVideoApp("");
        else if (id === "music")
            GlobalStates.openMusicApp();
        else if (id === "camera")
            GlobalStates.openCameraApp();
        else if (id === "email")
            GlobalStates.openEmailApp("");
        else if (id === "calendar")
            GlobalStates.openCalendarApp("");
        else if (id === "easyeffects")
            GlobalStates.openEasyEffectsApp("");
        else if (id === "livedraw")
            LiveDraw.open();
        else if (id === "usage")
            GlobalStates.openUsageApp("");
        else if (id === "modes")
            GlobalStates.openModesApp("");
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Appearance.rounding.small

        // Quick Enable All / Disable All bar
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                text: Translation.tr("%1 of %2 enabled").arg(root.enabledCount).arg(root.totalCount)
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.DemiBold
                color: Appearance.colors.colSubtext
            }

            Item { Layout.fillWidth: true }

            RippleButtonWithIcon {
                implicitHeight: 32
                buttonRadius: Appearance.rounding.full
                enabled: root.enabledCount < root.totalCount
                opacity: enabled ? 1 : 0.4
                colBackground: Appearance.colors.colPrimaryContainer
                colBackgroundHover: Appearance.colors.colPrimaryContainerHover
                colRipple: Appearance.colors.colPrimaryContainerActive
                colText: Appearance.colors.colOnPrimaryContainer
                materialIcon: "done_all"
                mainText: Translation.tr("Enable all")
                textPixelSize: Appearance.font.pixelSize.smaller
                iconPixelSize: Appearance.font.pixelSize.normal
                onClicked: root.setAllAppsEnabled(true)
            }

            RippleButtonWithIcon {
                implicitHeight: 32
                buttonRadius: Appearance.rounding.full
                enabled: root.enabledCount > 0
                opacity: enabled ? 1 : 0.4
                colBackground: Appearance.colors.colSecondaryContainer
                colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                colRipple: Appearance.colors.colSecondaryContainerActive
                colText: Appearance.colors.colOnSecondaryContainer
                materialIcon: "block"
                mainText: Translation.tr("Disable all")
                textPixelSize: Appearance.font.pixelSize.smaller
                iconPixelSize: Appearance.font.pixelSize.normal
                onClicked: root.setAllAppsEnabled(false)
            }
        }

        StyledFlickable {
            id: appsFlick
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: appsGrid.implicitHeight + 6
            clip: true

            Grid {
                id: appsGrid
                width: appsFlick.width
                columns: width >= 580 ? 2 : 1
                spacing: 8
                readonly property real cardWidth: (width - spacing * (columns - 1)) / columns

                Repeater {
                    model: root.appEntries

                    delegate: Rectangle {
                        id: card
                        required property var modelData

                        readonly property bool isOn: Boolean(modelData.enabled)
                        readonly property bool hasCustomLogo: String(modelData.customLogo ?? "").length > 0

                        width: appsGrid.cardWidth
                        height: 76
                        radius: Appearance.rounding.normal
                        color: cardHover.hovered
                            ? (isOn ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer1Hover)
                            : (isOn ? Appearance.colors.colLayer2 : Appearance.colors.colLayer1)

                        Behavior on color {
                            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                        }

                        HoverHandler { id: cardHover }

                        RowLayout {
                            anchors {
                                fill: parent
                                leftMargin: 12
                                rightMargin: 12
                            }
                            spacing: 12

                            // Icon inside its MaterialShape (same pattern as Settings Apps)
                            Item {
                                Layout.alignment: Qt.AlignVCenter
                                implicitWidth: 44
                                implicitHeight: 44

                                MaterialShape {
                                    anchors.fill: parent
                                    shape: card.isOn ? card.modelData.shape : MaterialShape.Shape.Circle
                                    color: card.isOn
                                        ? Appearance.colors.colPrimaryContainer
                                        : Appearance.colors.colSurfaceContainerHighest

                                    Behavior on color {
                                        animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                                    }
                                }

                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    visible: !card.hasCustomLogo
                                    text: String(card.modelData.symbol ?? "apps")
                                    iconSize: 22
                                    fill: card.isOn ? 1 : 0
                                    color: card.isOn
                                        ? Appearance.colors.colOnPrimaryContainer
                                        : Appearance.colors.colOnSurfaceVariant
                                }

                                Image {
                                    anchors.centerIn: parent
                                    visible: card.hasCustomLogo
                                    width: 28
                                    height: 28
                                    source: String(card.modelData.customLogo ?? "")
                                    sourceSize: Qt.size(72, 72)
                                    fillMode: Image.PreserveAspectFit
                                    asynchronous: !Appearance.kdePlatformTheme || !source.toString().startsWith("image://")
                                    cache: false
                                    smooth: true
                                    mipmap: true
                                    opacity: card.isOn ? 1.0 : 0.45
                                    onStatusChanged: {
                                        const fb = String(card.modelData.customLogoFallback ?? "");
                                        if (status === Image.Error && fb.length > 0 && source.toString() !== fb)
                                            source = fb;
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 1

                                StyledText {
                                    Layout.fillWidth: true
                                    text: String(card.modelData.title ?? "")
                                    font.family: Appearance.font.family.title
                                    font.variableAxes: Appearance.font.variableAxes.titleRounded
                                    font.pixelSize: Appearance.font.pixelSize.normal
                                    font.weight: Font.Bold
                                    color: card.isOn ? Appearance.colors.colOnLayer2 : Appearance.colors.colOnLayer1
                                    opacity: card.isOn ? 1.0 : 0.72
                                    elide: Text.ElideRight
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: String(card.modelData.summary ?? "")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    color: Appearance.colors.colSubtext
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }
                            }

                            RippleButton {
                                Layout.alignment: Qt.AlignVCenter
                                implicitHeight: 32
                                implicitWidth: openRow.implicitWidth + 18
                                buttonRadius: Appearance.rounding.full
                                buttonRadiusPressed: Appearance.rounding.small
                                enabled: card.isOn && Boolean(card.modelData.canOpen)
                                opacity: enabled ? 1 : 0.35
                                colBackground: Appearance.colors.colSecondaryContainer
                                colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                                colRipple: Appearance.colors.colSecondaryContainerActive
                                onClicked: root.openApp(card.modelData.id)

                                contentItem: Item {
                                    RowLayout {
                                        id: openRow
                                        anchors.centerIn: parent
                                        spacing: 4
                                        MaterialSymbol {
                                            text: "open_in_new"
                                            iconSize: 15
                                            color: Appearance.colors.colOnSecondaryContainer
                                        }
                                        StyledText {
                                            text: Translation.tr("Open")
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            font.weight: Font.DemiBold
                                            color: Appearance.colors.colOnSecondaryContainer
                                        }
                                    }
                                }
                            }

                            StyledSwitch {
                                Layout.alignment: Qt.AlignVCenter
                                sizeScale: 0.78
                                checked: card.isOn
                                activeColor: Appearance.colors.colPrimary
                                activeThumbColor: Appearance.colors.colOnPrimary
                                inactiveColor: Appearance.colors.colSurfaceContainerHighest
                                onToggled: root.setAppEnabled(card.modelData.id, checked)
                            }
                        }
                    }
                }
            }
        }
    }
}
