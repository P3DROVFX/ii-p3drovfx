import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.clock.components

/**
 * Clock: the time, hh:mm, and nothing else — the number the tile is about in
 * tall, condensed digits (Google Sans Flex pulled narrow and heavy).
 * Square: hours over minutes, because stacking buys far larger digits than one
 * line in an icon-sized tile (the alarm tiles' rule). Wide: one line, the
 * colon in primary as the only accent. A click opens the Clock app.
 */
UtilityTile {
    id: tile

    readonly property date now: DateTime.clock.date
    readonly property bool twelveHour: ClockFormat.use12Hour
    readonly property string hours: {
        const h = tile.now.getHours();
        return tile.twelveHour ? String(((h + 11) % 12) + 1) : ClockFormat.pad(h);
    }
    readonly property string minutes: ClockFormat.pad(tile.now.getMinutes())
    readonly property string meridiem: tile.now.getHours() < 12 ? "AM" : "PM"
    // Narrower and heavier than the panels' digits: the tile is short, so the
    // glyphs gain their height by giving up width.
    readonly property var tallAxes: ({ "wght": 800, "wdth": 25, "ROND": 100 })

    tooltipText: Qt.formatDate(tile.now, "dddd, d MMMM")
    panelSubtitle: ""

    function activate() {
        GlobalStates.openClockApp();
        return true;
    }

    // ── Square: hours over minutes ──────────────────────────────────────
    squareFace: Component {
        Item {
            anchors.fill: parent
            WidgetPlate {
                anchors.centerIn: parent
                width: tile.plateSize(0.9)
                outlined: tile.outlined
                height: width
                shapeName: tile.widgetShape
                renderScale: tile.renderScale
                color: tile.softPlate
            }
            ColumnLayout {
                anchors.centerIn: parent
                scale: tile.widgetShape ? 0.72 : 1
                spacing: -Math.round(tile.side * 0.2)
                TileValue {
                    Layout.alignment: Qt.AlignHCenter
                    text: tile.hours
                    color: tile.contentColor
                    font.variableAxes: tile.tallAxes
                    font.pixelSize: Math.round(tile.side * 0.48)
                }
                TileValue {
                    Layout.alignment: Qt.AlignHCenter
                    text: tile.minutes
                    color: tile.primary
                    font.variableAxes: tile.tallAxes
                    font.pixelSize: Math.round(tile.side * 0.48)
                }
            }
        }
    }

    // ── Wide: one line, as tall as the card allows ──────────────────────
    readonly property int wideSize: Math.round(tile.height * (tile.widgetShape ? 0.56 : 0.9))
    component TimePair: TileValue {
        color: tile.contentColor
        font.variableAxes: tile.tallAxes
        font.pixelSize: tile.wideSize
        horizontalAlignment: Text.AlignHCenter
        width: tile.widgetShape ? Math.round(tile.height * 0.78) : implicitWidth
        WidgetPlate {
            z: -1
            anchors.centerIn: parent
            width: Math.round(tile.height * 0.82)
            height: width
            shapeName: tile.widgetShape
            renderScale: tile.renderScale
            color: tile.softPlate
        }
    }

    wideFace: Component {
        Item {
            anchors.fill: parent
            Row {
                id: wideRow
                anchors.centerIn: parent
                spacing: Math.round(tile.wideSize * (tile.widgetShape ? 0.22 : 0.06))

                TimePair {
                    id: hoursText
                    text: tile.hours
                }
                Item {
                    id: colon
                    readonly property real dot: Math.max(3, Math.round(tile.wideSize * 0.11))
                    readonly property real middle: hoursText.y + hoursText.baselineOffset - tile.wideSize * 0.36
                    width: colon.dot
                    height: hoursText.height
                    Repeater {
                        model: 2
                        delegate: Rectangle {
                            required property int index
                            width: colon.dot
                            height: colon.dot
                            radius: colon.dot / 2
                            color: tile.primary
                            y: colon.middle - colon.dot / 2 + (index === 0 ? -1 : 1) * Math.round(tile.wideSize * 0.16)
                        }
                    }
                }
                TimePair { text: tile.minutes }
                TileCaption {
                    id: meridiemText
                    visible: tile.twelveHour
                    y: hoursText.baselineOffset - meridiemText.baselineOffset
                    text: tile.meridiem
                    color: tile.captionColor
                    font.pixelSize: tile.captionSize
                }
            }
        }
    }
}
