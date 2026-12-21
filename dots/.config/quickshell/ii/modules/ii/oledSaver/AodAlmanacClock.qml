pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.background.widgets.media

Item {
    id: root

    required property int notificationCount
    property bool running: true

    readonly property bool stacked: width < height * 1.1
    readonly property real unit: Math.min(width / (stacked ? 11 : 22), height / (stacked ? 20 : 12))
    readonly property color ink: "#e4e4e4"
    readonly property color muted: "#999999"
    readonly property var player: Config.options.lock.nowPlaying ? MprisController.activePlayer : null
    readonly property bool weatherAvailable: Config.options.lock.showWeather && Weather.data?.wCode != null
    readonly property var alarm: running && Config.options.lock.showAlarm ? AlarmService.nextAlarm(DateTime.clock.date) : null

    component Label: Text {
        property int emphasis: 500
        color: root.ink
        textFormat: Text.PlainText
        font.family: Appearance.font.family.main
        font.variableAxes: ({ "wght": emphasis, "ROND": 100 })
        font.pixelSize: Math.max(1, Math.round(root.unit * 0.39))
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }

    component Status: Row {
        id: status
        required property string symbol
        required property string value
        spacing: root.unit * 0.09
        MaterialSymbol {
            anchors.verticalCenter: parent.verticalCenter
            text: status.symbol
            iconSize: root.unit * 0.47
            color: root.muted
            fill: 1
        }
        Label {
            anchors.verticalCenter: parent.verticalCenter
            text: status.value
            emphasis: 620
        }
    }

    Grid {
        anchors.centerIn: parent
        columns: root.stacked ? 1 : 2
        spacing: root.unit * 1.3
        verticalItemAlignment: Grid.AlignVCenter
        horizontalItemAlignment: Grid.AlignHCenter

        Column {
            width: root.unit * 8.6
            spacing: root.unit * 0.32

            Label {
                width: parent.width
                text: DateTime.dayNameLong + "  ·  " + DateTime.dayOfMonth
                    + (DateTime.use12HourClock ? "  " + DateTime.meridiem.toUpperCase() : "")
                color: root.muted
                font.pixelSize: Math.round(root.unit * 0.52)
            }
            Label {
                width: parent.width
                height: root.unit * 2.55
                text: DateTime.hours + ":" + DateTime.minutes
                emphasis: 720
                font.pixelSize: Math.round(root.unit * 3.05)
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 1
            }
            Row {
                spacing: root.unit * 0.48
                scale: Math.min(1, parent.width / Math.max(1, implicitWidth))
                transformOrigin: Item.Left
                Status {
                    visible: root.notificationCount >= 0
                    symbol: "notifications"
                    value: String(root.notificationCount)
                }
                Status {
                    visible: root.weatherAvailable
                    symbol: visible ? Icons.getWeatherIcon(Weather.data.wCode) : "cloud"
                    value: Weather.data?.temp ?? ""
                }
                Status {
                    visible: Battery.available
                    symbol: Battery.isCharging ? "bolt" : Icons.getBatteryIcon(Battery.percent)
                    value: Battery.percent + "%"
                }
                Status {
                    visible: !!root.alarm
                    symbol: "alarm"
                    value: root.alarm ? Qt.locale().toString(root.alarm.at, Config.options.time.format) : ""
                }
            }

            Column {
                visible: !!root.player?.trackTitle
                width: parent.width
                topPadding: root.unit * 0.22
                spacing: root.unit * 0.42
                Rectangle {
                    width: parent.width
                    height: Math.max(1, root.unit * 0.025)
                    color: "#303030"
                }
                Row {
                    width: parent.width
                    spacing: root.unit * 0.28
                    MediaShapedArt {
                        id: cover
                        width: root.unit * 1.32
                        height: width
                        source: root.running && root.player?.trackTitle ? CoverArt.source(MprisController.artUrl) : ""
                        shape: MaterialShape.Shape.Cookie12Sided
                        placeholderColor: "#262626"
                        placeholderIconColor: root.muted
                        layer.enabled: true
                        layer.effect: MultiEffect { saturation: -1 }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - cover.width - stateIcon.width - 2 * parent.spacing
                        Label {
                            width: parent.width
                            text: root.player?.trackTitle ?? ""
                            emphasis: 650
                        }
                        Label {
                            width: parent.width
                            text: root.player?.trackArtist ?? ""
                            visible: text.length > 0
                            color: root.muted
                            font.pixelSize: Math.round(root.unit * 0.32)
                        }
                    }
                    MaterialSymbol {
                        id: stateIcon
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.player?.isPlaying ? "graphic_eq" : "pause"
                        iconSize: root.unit * 0.52
                        color: root.muted
                    }
                }
            }
        }

        Column {
            id: month
            readonly property int firstDay: Config.options.time.firstDayOfWeek
            // Config starts at Monday (0), JavaScript at Sunday (0).
            readonly property int monthStart: {
                const now = DateTime.clock.date;
                return new Date(now.getFullYear(), now.getMonth(), 1).getDay();
            }
            readonly property int leading: (monthStart + 6 - firstDay) % 7
            readonly property real cell: root.unit * 1.04
            width: cell * 7
            spacing: root.unit * 0.22
            Row {
                width: parent.width
                Label {
                    width: parent.width - year.width
                    text: DateTime.monthNameLong
                    emphasis: 700
                    font.pixelSize: Math.round(root.unit * 0.55)
                }
                Label {
                    id: year
                    anchors.verticalCenter: parent.verticalCenter
                    text: DateTime.yearLong
                    color: root.muted
                }
            }
            Grid {
                columns: 7
                Repeater {
                    model: 7
                    Label {
                        required property int index
                        width: month.cell
                        height: root.unit * 0.68
                        horizontalAlignment: Text.AlignHCenter
                        text: Qt.locale().dayName((month.firstDay + 1 + index) % 7, Locale.NarrowFormat)
                        color: root.muted
                        font.pixelSize: Math.round(root.unit * 0.31)
                    }
                }
                Repeater {
                    model: month.leading + DateTime.daysInMonth
                    Item {
                        id: cellItem
                        required property int index
                        readonly property int day: index - month.leading + 1
                        readonly property bool today: day === DateTime.dayNumber
                        width: month.cell
                        height: root.unit * 0.9
                        Rectangle {
                            anchors.centerIn: parent
                            visible: cellItem.today
                            width: root.unit * 0.8
                            height: width
                            radius: width / 2
                            color: root.ink
                        }
                        Label {
                            anchors.centerIn: parent
                            text: cellItem.day > 0 ? String(cellItem.day) : ""
                            color: cellItem.today ? "black" : cellItem.day < DateTime.dayNumber ? root.muted : root.ink
                            emphasis: cellItem.today ? 800 : 480
                        }
                    }
                }
            }
        }
    }
}
