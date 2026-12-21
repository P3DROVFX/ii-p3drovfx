pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.clock.components
import qs.services
import qs.modules.common.widgets
import qs.weather.components

/**
 * Settings page matching proto_settings.png:
 * Two equal full-height l1 panels side-by-side (stacked on narrow windows):
 * 1) OpenWeather: Cookie9Sided primary key badge, status chip, single-box masked API KEY
 *    input with inline visibility + paste buttons, Test key + Get a free key, and 3 icon
 *    info rows with dashed error Clear button.
 * 2) Units & updates: 4 horizontal rows (label + WeatherSegmented with checkmark) and
 *    3 connected secondaryContainer toggle rows.
 */
WeatherPage {
    id: root

    property bool showKey: false
    property string keyDraft: WeatherAppService.apiKey
    property int cacheKb: WeatherAppService.cacheSizeEstimateKb()

    readonly property bool twoCol: root.layoutWidth >= 860
    readonly property var units: WeatherAppService.settings?.units ?? ({ temp: "C", wind: "kmh", pressure: "hpa" })
    readonly property int refreshMin: Number(WeatherAppService.settings?.refreshMinutes ?? 15)

    readonly property string statusText: {
        if (!WeatherAppService.hasKey && root.keyDraft.trim().length === 0) return Translation.tr("Optional");
        if (WeatherAppService.keyCheckState === "checking") return Translation.tr("Checking");
        if (WeatherAppService.keyCheckState === "valid") return Translation.tr("Key works");
        if (WeatherAppService.keyCheckState === "invalid" || WeatherAppService.authError) return Translation.tr("Not accepted");
        return Translation.tr("Not checked");
    }

    readonly property string statusIcon: {
        if (WeatherAppService.keyCheckState === "valid") return "verified";
        if (WeatherAppService.keyCheckState === "invalid" || WeatherAppService.authError) return "error";
        return "key";
    }

    readonly property color statusBg: {
        if (WeatherAppService.keyCheckState === "valid") return WeatherStyle.colTertiaryContainer;
        if (WeatherAppService.keyCheckState === "invalid" || WeatherAppService.authError) return WeatherStyle.colErrorContainer;
        return WeatherStyle.colLayer2;
    }

    readonly property color statusFg: {
        if (WeatherAppService.keyCheckState === "valid") return WeatherStyle.colOnTertiaryContainer;
        if (WeatherAppService.keyCheckState === "invalid" || WeatherAppService.authError) return WeatherStyle.colOnErrorContainer;
        return WeatherStyle.colSubtext;
    }

    Connections {
        target: WeatherAppService
        function onApiKeyChanged() {
            if (root.keyDraft !== WeatherAppService.apiKey)
                root.keyDraft = WeatherAppService.apiKey;
        }
    }

    StyledFlickable {
        id: flick
        anchors.fill: parent
        clip: true
        interactive: !root.twoCol || contentHeight > height
        contentWidth: width
        contentHeight: Math.max(height, settingsGrid.implicitHeight)

        GridLayout {
            id: settingsGrid
            width: flick.width
            height: root.twoCol ? Math.max(flick.height, implicitHeight) : implicitHeight
            columns: root.twoCol ? 2 : 1
            columnSpacing: WeatherStyle.tileGap
            rowSpacing: WeatherStyle.tileGap
            uniformCellWidths: root.twoCol

            // ── Left card: OpenWeather (optional map layers) & cache ────
            WeatherTile {
                Layout.fillWidth: true
                Layout.fillHeight: root.twoCol
                implicitHeight: owmCol.implicitHeight + 44
                surface: "l1"
                tilePadding: 22

                ColumnLayout {
                    id: owmCol
                    anchors.fill: parent
                    spacing: 14

                    // Header: Cookie9Sided primary key + title + status pill
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        WeatherShapeIcon {
                            shape: MaterialShape.Shape.Cookie9Sided
                            symbol: "key"
                            boxSize: 48
                            iconSize: 24
                            colShape: WeatherStyle.colPrimary
                            colIcon: WeatherStyle.colOnPrimary
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            StyledText {
                                text: Translation.tr("OpenWeather")
                                font.family: WeatherStyle.fontMain
                                font.pixelSize: WeatherStyle.textSectionTitle
                                font.weight: Font.Bold
                                color: WeatherStyle.colOnSurface
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Free plan · optional for weather map layers")
                                font.family: WeatherStyle.fontMain
                                font.pixelSize: WeatherStyle.textCaption
                                color: WeatherStyle.colSubtext
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            implicitHeight: 32
                            implicitWidth: statusRow.implicitWidth + 22
                            radius: WeatherStyle.pill(32)
                            color: root.statusBg

                            RowLayout {
                                id: statusRow
                                anchors.centerIn: parent
                                spacing: 5

                                MaterialSymbol {
                                    text: root.statusIcon
                                    iconSize: 16
                                    fill: 1
                                    color: root.statusFg
                                }

                                StyledText {
                                    text: root.statusText
                                    font.family: WeatherStyle.fontMain
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    color: root.statusFg
                                }
                            }
                        }
                    }

                    // API KEY caption + single rounded container with inline visibility & paste
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        WeatherCaption {
                            text: Translation.tr("API key")
                            colText: WeatherStyle.colOnSurface
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 54
                            radius: 16
                            color: keyInput.activeFocus ? WeatherStyle.colFieldHover : WeatherStyle.colField

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 8
                                spacing: 10

                                MaterialSymbol {
                                    text: "key"
                                    iconSize: 20
                                    color: WeatherStyle.colSubtext
                                }

                                StyledTextInput {
                                    id: keyInput
                                    Layout.fillWidth: true
                                    clip: true
                                    text: root.keyDraft
                                    echoMode: root.showKey ? TextInput.Normal : TextInput.Password
                                    font.family: WeatherStyle.fontMain
                                    font.pixelSize: 15
                                    font.weight: Font.DemiBold
                                    color: WeatherStyle.colOnSurface
                                    onTextChanged: root.keyDraft = text
                                    onAccepted: WeatherAppService.setApiKey(root.keyDraft)

                                    StyledText {
                                        anchors.fill: parent
                                        visible: keyInput.text.length === 0
                                        verticalAlignment: Text.AlignVCenter
                                        text: Translation.tr("Paste OpenWeather API key")
                                        font.family: WeatherStyle.fontMain
                                        font.pixelSize: 14
                                        color: WeatherStyle.colSubtext
                                    }
                                }

                                ClockIconButton {
                                    symbol: root.showKey ? "visibility_off" : "visibility"
                                    size: 40
                                    iconSize: 20
                                    tooltip: root.showKey ? Translation.tr("Hide key") : Translation.tr("Show key")
                                    onClicked: root.showKey = !root.showKey
                                }

                                ClockIconButton {
                                    symbol: "content_paste"
                                    size: 40
                                    iconSize: 20
                                    tooltip: Translation.tr("Paste")
                                    onClicked: {
                                        keyInput.selectAll();
                                        keyInput.paste();
                                    }
                                }
                            }
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: (WeatherAppService.keyCheckState === "invalid" || WeatherAppService.authError)
                            ? Translation.tr("OpenWeather returned 401. Newly created keys require email confirmation and can take 10 minutes to 2 hours to activate.")
                            : Translation.tr("Kept in your system keyring. Weather, forecast and air quality use Open-Meteo without a key; add a free OpenWeather key to unlock precipitation, clouds, wind, temperature and pressure map overlays.")
                        font.family: WeatherStyle.fontMain
                        font.pixelSize: WeatherStyle.textCaption
                        color: (WeatherAppService.keyCheckState === "invalid" || WeatherAppService.authError)
                            ? WeatherStyle.colError
                            : WeatherStyle.colSubtext
                    }

                    // Action buttons: Test key (filled), Get a free key (tonal), Save (when dirty)
                    Flow {
                        Layout.fillWidth: true
                        spacing: 10

                        ClockButton {
                            label: Translation.tr("Test key")
                            symbol: "check_circle"
                            variant: "filled"
                            enabled: root.keyDraft.trim().length > 0 && WeatherAppService.keyCheckState !== "checking"
                            opacity: enabled ? 1.0 : 0.55
                            onClicked: {
                                if (root.keyDraft.trim() !== WeatherAppService.apiKey)
                                    WeatherAppService.setApiKey(root.keyDraft);
                                WeatherAppService.testApiKey(root.keyDraft);
                            }
                        }

                        ClockButton {
                            label: Translation.tr("Get a free key")
                            symbol: "open_in_new"
                            variant: "tonal"
                            onClicked: Qt.openUrlExternally("https://home.openweathermap.org/api_keys")
                        }

                        ClockButton {
                            visible: root.keyDraft.trim() !== WeatherAppService.apiKey
                            label: Translation.tr("Save key")
                            symbol: "save"
                            variant: "tonal"
                            onClicked: WeatherAppService.setApiKey(root.keyDraft)
                        }
                    }

                    // 3 connected icon info rows (exact prototype)
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        spacing: 3

                        // Row 1: requests per place
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 62
                            topLeftRadius: WeatherStyle.radiusLarge
                            topRightRadius: WeatherStyle.radiusLarge
                            bottomLeftRadius: WeatherStyle.radiusJoin
                            bottomRightRadius: WeatherStyle.radiusJoin
                            color: WeatherStyle.colLayer2

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 16
                                spacing: 14

                                MaterialSymbol {
                                    text: "swap_vert"
                                    iconSize: 22
                                    color: WeatherStyle.colSubtext
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    StyledText {
                                        text: Translation.tr("2 requests per place")
                                        font.family: WeatherStyle.fontMain
                                        font.pixelSize: WeatherStyle.textBody
                                        font.weight: Font.Bold
                                        color: WeatherStyle.colOnSurface
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: Translation.tr("Open-Meteo keyless · weather, 5-day forecast and air quality")
                                        font.family: WeatherStyle.fontMain
                                        font.pixelSize: 12
                                        color: WeatherStyle.colSubtext
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }

                        // Row 2: session calls
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 62
                            radius: WeatherStyle.radiusJoin
                            color: WeatherStyle.colLayer2

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 16
                                spacing: 14

                                MaterialSymbol {
                                    text: "speed"
                                    iconSize: 22
                                    color: WeatherStyle.colSubtext
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    StyledText {
                                        text: Translation.tr("%1 requests this session").arg(WeatherAppService.sessionCalls)
                                        font.family: WeatherStyle.fontMain
                                        font.pixelSize: WeatherStyle.textBody
                                        font.weight: Font.Bold
                                        color: WeatherStyle.colOnSurface
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: Translation.tr("Max 2 concurrent · 12 s timeout · unit changes use 0 requests")
                                        font.family: WeatherStyle.fontMain
                                        font.pixelSize: 12
                                        color: WeatherStyle.colSubtext
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }

                        // Row 3: Cache + dashed Clear button in colError
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 66
                            topLeftRadius: WeatherStyle.radiusJoin
                            topRightRadius: WeatherStyle.radiusJoin
                            bottomLeftRadius: WeatherStyle.radiusLarge
                            bottomRightRadius: WeatherStyle.radiusLarge
                            color: WeatherStyle.colLayer2

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 16
                                anchors.rightMargin: 14
                                spacing: 14

                                MaterialSymbol {
                                    text: "database"
                                    iconSize: 22
                                    color: WeatherStyle.colSubtext
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1

                                    StyledText {
                                        text: Translation.tr("Cache · %1 places · %2 KB")
                                            .arg(WeatherAppService.places.length)
                                            .arg(root.cacheKb)
                                        font.family: WeatherStyle.fontMain
                                        font.pixelSize: WeatherStyle.textBody
                                        font.weight: Font.Bold
                                        color: WeatherStyle.colOnSurface
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: Translation.tr("Shown at once when the app opens")
                                        font.family: WeatherStyle.fontMain
                                        font.pixelSize: 12
                                        color: WeatherStyle.colSubtext
                                        elide: Text.ElideRight
                                    }
                                }

                                // Dashed error Clear button (exact prototype)
                                RippleButton {
                                    implicitHeight: 40
                                    implicitWidth: clearRow.implicitWidth + 32
                                    buttonRadius: WeatherStyle.pill(40)
                                    buttonRadiusPressed: WeatherStyle.radiusSmall
                                    colBackground: "transparent"
                                    colBackgroundHover: WeatherStyle.tint(WeatherStyle.colError, 0.10)
                                    colRipple: WeatherStyle.tint(WeatherStyle.colError, 0.18)
                                    onClicked: {
                                        WeatherAppService.clearCache();
                                        root.cacheKb = 0;
                                    }

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: parent.buttonRadius
                                        color: "transparent"
                                        border.width: 1.5
                                        border.color: WeatherStyle.colError
                                    }

                                    contentItem: Item {
                                        RowLayout {
                                            id: clearRow
                                            anchors.centerIn: parent
                                            spacing: 6

                                            MaterialSymbol {
                                                Layout.alignment: Qt.AlignVCenter
                                                Layout.preferredWidth: 18
                                                Layout.preferredHeight: 18
                                                verticalAlignment: Text.AlignVCenter
                                                horizontalAlignment: Text.AlignHCenter
                                                text: "delete"
                                                iconSize: 18
                                                color: WeatherStyle.colError
                                            }

                                            StyledText {
                                                Layout.alignment: Qt.AlignVCenter
                                                verticalAlignment: Text.AlignVCenter
                                                text: Translation.tr("Clear")
                                                font.family: WeatherStyle.fontMain
                                                font.pixelSize: 14
                                                font.weight: Font.Bold
                                                color: WeatherStyle.colError
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Item { Layout.fillHeight: true }
                }
            }

            // ── Right card: Units & updates ─────────────────────────────
            WeatherTile {
                Layout.fillWidth: true
                Layout.fillHeight: root.twoCol
                implicitHeight: unitsCol.implicitHeight + 44
                surface: "l1"
                tilePadding: 22

                ColumnLayout {
                    id: unitsCol
                    anchors.fill: parent
                    spacing: 12

                    StyledText {
                        text: Translation.tr("Units & updates")
                        font.family: WeatherStyle.fontMain
                        font.pixelSize: WeatherStyle.textSectionTitle
                        font.weight: Font.Bold
                        color: WeatherStyle.colOnSurface
                    }

                    // 4 horizontal rows: Label (115 px) + WeatherSegmented (showCheck: true)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        StyledText {
                            Layout.preferredWidth: 115
                            text: Translation.tr("Temperature")
                            font.family: WeatherStyle.fontMain
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            color: WeatherStyle.colOnSurface
                        }

                        WeatherSegmented {
                            Layout.fillWidth: true
                            fillWidth: true
                            showCheck: true
                            colUnselected: WeatherStyle.colLayer2
                            colUnselectedHover: WeatherStyle.colLayer2Hover
                            colOnUnselected: WeatherStyle.colOnSurface
                            currentId: root.units.temp ?? "C"
                            items: [
                                { id: "C", label: "°C" },
                                { id: "F", label: "°F" }
                            ]
                            onSelected: id => WeatherAppService.setUnit("temp", id)
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        StyledText {
                            Layout.preferredWidth: 115
                            text: Translation.tr("Wind")
                            font.family: WeatherStyle.fontMain
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            color: WeatherStyle.colOnSurface
                        }

                        WeatherSegmented {
                            Layout.fillWidth: true
                            fillWidth: true
                            showCheck: true
                            colUnselected: WeatherStyle.colLayer2
                            colUnselectedHover: WeatherStyle.colLayer2Hover
                            colOnUnselected: WeatherStyle.colOnSurface
                            currentId: root.units.wind ?? "kmh"
                            items: [
                                { id: "kmh", label: "km/h" },
                                { id: "ms",  label: "m/s" },
                                { id: "mph", label: "mph" }
                            ]
                            onSelected: id => WeatherAppService.setUnit("wind", id)
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        StyledText {
                            Layout.preferredWidth: 115
                            text: Translation.tr("Pressure")
                            font.family: WeatherStyle.fontMain
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            color: WeatherStyle.colOnSurface
                        }

                        WeatherSegmented {
                            Layout.fillWidth: true
                            fillWidth: true
                            showCheck: true
                            colUnselected: WeatherStyle.colLayer2
                            colUnselectedHover: WeatherStyle.colLayer2Hover
                            colOnUnselected: WeatherStyle.colOnSurface
                            currentId: root.units.pressure ?? "hpa"
                            items: [
                                { id: "hpa",  label: "hPa" },
                                { id: "mmhg", label: "mmHg" },
                                { id: "inhg", label: "inHg" }
                            ]
                            onSelected: id => WeatherAppService.setUnit("pressure", id)
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12

                        StyledText {
                            Layout.preferredWidth: 115
                            text: Translation.tr("Refresh every")
                            font.family: WeatherStyle.fontMain
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            color: WeatherStyle.colOnSurface
                        }

                        WeatherSegmented {
                            Layout.fillWidth: true
                            fillWidth: true
                            showCheck: true
                            colUnselected: WeatherStyle.colLayer2
                            colUnselectedHover: WeatherStyle.colLayer2Hover
                            colOnUnselected: WeatherStyle.colOnSurface
                            currentId: String(root.refreshMin)
                            items: [
                                { id: "10", label: Translation.tr("10 min") },
                                { id: "15", label: Translation.tr("15 min") },
                                { id: "30", label: Translation.tr("30 min") },
                                { id: "60", label: Translation.tr("1 h") }
                            ]
                            onSelected: id => WeatherAppService.setRefreshMinutes(Number(id))
                        }
                    }

                    // 3 connected shell ConfigSwitch rows (native ripple, full-row click, M3E radii)
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 8
                        spacing: 3

                        ConfigSwitch {
                            text: Translation.tr("Refresh only while open")
                            description: Translation.tr("Closing the window stops every timer and request")
                            checked: true
                            enabled: false
                            isFirst: true
                            isLast: false
                            normalColor: WeatherStyle.colSecondaryContainer
                        }

                        ConfigSwitch {
                            text: Translation.tr("Current location first")
                            description: Translation.tr("Approximate, from your IP address")
                            checked: WeatherAppService.settings?.useLocation ?? true
                            isFirst: false
                            isLast: false
                            normalColor: checked ? WeatherStyle.colSecondaryContainer : WeatherStyle.colLayer2
                            onClicked: WeatherAppService.setUseLocation(checked)
                        }

                        ConfigSwitch {
                            text: Translation.tr("Descriptions in shell language")
                            description: Translation.tr("Uses your shell UI language for weather descriptions")
                            checked: WeatherAppService.settings?.followShellLanguage ?? true
                            isFirst: false
                            isLast: true
                            normalColor: checked ? WeatherStyle.colSecondaryContainer : WeatherStyle.colLayer2
                            onClicked: WeatherAppService.setFollowLanguage(checked)
                        }
                    }

                    Item { Layout.fillHeight: true }
                }
            }
        }
    }
}
