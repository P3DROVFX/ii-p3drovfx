pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.background.widgets.media
import qs.modules.settings.configs.widgets

/*
 * Settings page for the card-less 2x1 Lyrics desktop widget.
 * Exposes a live preview, the 3 color variants (surface, onSurface, primary)
 * driven by WidgetColorScheme, and the widget size slider.
 */
ContentPage {
    id: root
    forceWidth: false

    signal goBack

    readonly property var options: Config.options.background.widgets.media_lyrics

    WidgetPageHeader {
        title: Translation.tr("Lyrics Options")
        onBack: root.goBack()
    }

    WidgetPreviewStage {
        columns: 2
        rows: 1

        WidgetPreviewSlot {
            columnSpan: 2
            LyricsMediaWidget {
                anchors.centerIn: parent
                isPreview: true
                scale: parent.width / Math.max(1, implicitWidth)
            }
        }
    }

    ContentSection {
        title: Translation.tr("Lyrics (2x1)")
        icon: "lyrics"

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            WidgetPlacementNote {
                widgetId: "media_lyrics"
            }

            ContentSubsectionLabel {
                text: Translation.tr("Lyrics color")
            }

            ConfigSelectionArray {
                currentValue: root.options.colorVariant ?? "onSurface"
                onSelected: newValue => {
                    root.options.colorVariant = newValue;
                }
                options: [
                    {
                        displayName: Translation.tr("Surface"),
                        icon: "layers",
                        value: "surface"
                    },
                    {
                        displayName: Translation.tr("On Surface"),
                        icon: "contrast",
                        value: "onSurface"
                    },
                    {
                        displayName: Translation.tr("Primary"),
                        icon: "palette",
                        value: "primary"
                    }
                ]
            }

            WidgetSizeSlider {
                options: root.options
            }
        }
    }
}
