pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.ii.clock.components
import "utilities" as Utility

/**
 * What the weather widget shows over its card. The sky is a shape: the condition picks it
 * (rays for sun, puffs for cloud, a burst for thunder) and hovering morphs it.
 * Square: the temperature on the sky, and nothing else. Wide: the sky, the temperature in the clock's tall
 * digits, then by style — "now": condition and the day's high and low; "hours": the next
 * hours as columns; "range": where the day stands between its low and its high.
 */
Item {
    id: face

    property bool square: false
    property string style: "now"
    property bool hovered: false
    property string shapeName: ""
    property string iconFile: "clouds.png"
    property bool night: false
    property string temperature: "--°"
    property string condition: ""
    property string city: ""
    property color ink: "white"
    property color plate: Qt.rgba(1, 1, 1, 0.22)
    property color plateInk: face.ink
    property bool showCard: true
    property real renderScale: 1

    readonly property color soft: ColorUtils.applyAlpha(face.ink, 0.74)
    readonly property real pad: Math.round(face.height * 0.17)
    readonly property bool fahrenheit: Weather.useUSCS
    readonly property var today: Weather.forecastData[0] ?? null
    readonly property real low: face.today ? (face.fahrenheit ? face.today.minF : face.today.minC) : NaN
    readonly property real high: face.today ? (face.fahrenheit ? face.today.maxF : face.today.maxC) : NaN
    // Three-hour slots from midnight; the one we are in comes first.
    readonly property var hours: Array.from(Weather.hourlyData).slice(Math.floor(DateTime.clock.date.getHours() / 3)).slice(0, 5)
        .map(slot => ({ hour: Number(slot.time) / 100, temp: Number(face.fahrenheit ? slot.tempF : slot.tempC) }))

    readonly property bool clearNight: face.night && (face.iconFile === "sun.png" || face.iconFile === "sun-clouds.png")
    readonly property string skyShape: {
        if (face.shapeName !== "")
            return face.shapeName;
        if (face.clearNight)
            return face.hovered ? "Cookie12Sided" : "Cookie4Sided";
        switch (face.iconFile) {
        case "sun.png": return face.hovered ? "Sunny" : "VerySunny";
        case "sun-clouds.png": return face.hovered ? "VerySunny" : "Cookie9Sided";
        case "sun-clouds-rain.png": return face.hovered ? "Puffy" : "Clover4Leaf";
        case "lightning.png": return face.hovered ? "Boom" : "SoftBurst";
        case "clouds-snow.png": return face.hovered ? "Cookie6Sided" : "Flower";
        default: return face.hovered ? "Flower" : "Clover8Leaf";
        }
    }

    component Sky: Item {
        id: sky
        property real art: 0.9
        Utility.TileShape {
            anchors.fill: parent
            shapeName: face.skyShape
            color: face.plate
            renderScale: face.renderScale
        }
        Item {
            anchors.centerIn: parent
            width: sky.width * sky.art
            height: width
            scale: face.hovered ? 1.1 : 1
            Behavior on scale {
                animation: ClockStyle.motionDefault.numberAnimation.createObject(this)
            }
            Image {
                anchors.fill: parent
                visible: !face.clearNight
                source: "file://" + Directories.assetsPath + "/icons/weather/" + face.iconFile
                sourceSize: Qt.size(Math.ceil(width * face.renderScale * 2), Math.ceil(height * face.renderScale * 2))
                mipmap: true
            }
            // There is no moon among the pictures.
            Utility.TileSymbol {
                anchors.centerIn: parent
                visible: face.clearNight
                text: face.iconFile === "sun.png" ? "bedtime" : "nights_stay"
                fill: 1
                iconSize: Math.round(parent.width * 0.78)
                color: face.plateInk
            }
        }
    }

    // ── Square ──────────────────────────────────────────────────────────
    Loader {
        anchors.fill: parent
        active: face.square
        sourceComponent: Item {
            Utility.TileShape {
                anchors.centerIn: parent
                width: Math.round(parent.height * (face.showCard ? 0.82 : 1))
                height: width
                shapeName: face.skyShape
                outlined: !face.showCard
                color: face.plate
                renderScale: face.renderScale
            }
            Utility.TileValue {
                anchors.centerIn: parent
                // The digits alone are centred; the degree sign hangs off them.
                anchors.horizontalCenterOffset: Math.round(font.pixelSize * 0.1)
                text: face.temperature
                color: face.showCard ? face.ink : face.plateInk
                font.pixelSize: Math.round(parent.height * 0.4)
            }
        }
    }

    // ── Wide ────────────────────────────────────────────────────────────
    Loader {
        anchors.fill: parent
        active: !face.square
        sourceComponent: Item {
            id: wide

            Sky {
                id: sky
                x: face.pad
                anchors.verticalCenter: parent.verticalCenter
                width: parent.height - face.pad * 2
                height: width
            }
            Utility.TileValue {
                id: number
                anchors.left: sky.right
                anchors.leftMargin: Math.round(face.height * 0.2)
                anchors.verticalCenter: parent.verticalCenter
                text: face.temperature
                color: face.ink
                font.pixelSize: Math.round(face.height * 0.56)
            }
            Loader {
                anchors.left: number.right
                anchors.leftMargin: Math.round(face.height * 0.26)
                anchors.right: parent.right
                anchors.rightMargin: Math.round(face.height * 0.36)
                height: parent.height
                sourceComponent: face.style === "hours" && face.hours.length > 0 ? hoursFace
                    : face.style === "range" && face.high > face.low ? rangeFace : nowFace
            }
        }
    }

    component Title: Utility.TileText {
        color: face.ink
        font.family: Appearance.font.family.main
        font.variableAxes: ({ "wght": 720, "wdth": 104, "ROND": 100 })
        font.pixelSize: Math.round(face.height * 0.25)
        elide: Text.ElideRight
    }
    component Note: Utility.TileText {
        color: face.soft
        font.family: Appearance.font.family.main
        font.variableAxes: ({ "wght": 620, "wdth": 92, "ROND": 100 })
        font.pixelSize: Math.round(face.height * 0.21)
        elide: Text.ElideRight
    }

    Component {
        id: nowFace
        Item {
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                Title {
                    width: parent.width
                    text: face.condition
                }
                Note {
                    width: parent.width
                    text: isNaN(face.high) ? face.city : `↑${face.high}°   ↓${face.low}°`
                }
            }
        }
    }

    Component {
        id: hoursFace
        Row {
            id: columns
            readonly property real cell: width / face.hours.length
            readonly property real coldest: Math.min(...face.hours.map(slot => slot.temp))
            readonly property real warmest: Math.max(...face.hours.map(slot => slot.temp))
            Repeater {
                model: face.hours
                Item {
                    id: column
                    required property var modelData
                    required property int index
                    width: columns.cell
                    height: columns.height
                    readonly property real room: face.height * 0.42
                    readonly property real share: columns.warmest > columns.coldest
                        ? (column.modelData.temp - columns.coldest) / (columns.warmest - columns.coldest) : 0.5
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: face.height * 0.17 + column.room - height
                        width: Math.round(Math.min(columns.cell * 0.5, face.height * 0.17))
                        height: Math.max(width, Math.round(column.room * (0.36 + 0.64 * column.share)))
                        radius: width / 2
                        color: column.index === 0 ? face.ink : ColorUtils.applyAlpha(face.ink, 0.32)
                    }
                    Note {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: face.height * 0.62
                        text: column.modelData.hour
                        color: column.index === 0 ? face.ink : face.soft
                        font.pixelSize: Math.round(face.height * 0.18)
                    }
                }
            }
        }
    }

    // The day as a Material slider: how far the temperature has come from the low.
    Component {
        id: rangeFace
        Item {
            id: range
            readonly property real share: Math.max(0, Math.min(1,
                ((parseFloat(face.temperature) || 0) - face.low) / (face.high - face.low)))
            readonly property real thick: Math.round(face.height * 0.17)
            readonly property real handle: Math.max(3, Math.round(face.height * 0.07))
            readonly property real gap: Math.max(2, Math.round(face.height * 0.05))
            readonly property real reach: Math.round((width - handle) * share)

            Item {
                y: Math.round(face.height * 0.2)
                width: parent.width
                height: Math.round(face.height * 0.28)
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(0, range.reach - range.gap)
                    height: range.thick
                    radius: height / 2
                    topRightRadius: 2
                    bottomRightRadius: 2
                    color: ColorUtils.applyAlpha(face.ink, 0.62)
                }
                Rectangle {
                    x: range.reach
                    width: range.handle
                    height: parent.height
                    radius: width / 2
                    color: face.ink
                }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    x: range.reach + range.handle + range.gap
                    width: Math.max(0, range.width - x)
                    height: range.thick
                    radius: height / 2
                    topLeftRadius: 2
                    bottomLeftRadius: 2
                    color: ColorUtils.applyAlpha(face.ink, 0.26)
                }
            }
            Note {
                y: Math.round(face.height * 0.55)
                text: face.low + "°"
            }
            Note {
                anchors.right: parent.right
                y: Math.round(face.height * 0.55)
                text: face.high + "°"
                color: face.ink
            }
        }
    }
}
