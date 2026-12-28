import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.monitor

/**
 * Top row of the hardware page: OS summary card (primary container), Shell logo card,
 * and the stacked Uptime + Installed age cards.
 */
Item {
    id: root
    property int columns: 12
    property int osEnd: 7
    property int shellEnd: 10

    readonly property int gap: MonitorStyle.gap
    readonly property real colW: (root.width - (root.columns - 1) * root.gap) / root.columns
    function colX(c: int): real { return (c - 1) * (root.colW + root.gap); }
    function spanW(c1: int, c2: int): real { return (c2 - c1) * root.colW + (c2 - c1 - 1) * root.gap; }

    readonly property var osInfo: MonitorData.machine?.os ?? ({ name: "", id: "" })
    readonly property string osName: root.osInfo.name || ""
    readonly property string osId: String(root.osInfo.id || "").toLowerCase()
    readonly property bool isArch: root.osId === "arch" || root.osName.startsWith("Arch")
    readonly property bool isFedora: root.osId === "fedora" || root.osName.startsWith("Fedora")
    readonly property var facts: MonitorSystem.facts

    readonly property int upMinutes: {
        const beat = MonitorData.beat;
        const sec = MonitorData.tick?.uptime;
        if (sec === null || sec === undefined || !isFinite(sec))
            return -1;
        return Math.max(0, Math.round(sec / 60));
    }

    function _hex(c: color): string {
        return Qt.rgba(c.r, c.g, c.b, 1).toString();
    }
    function distroIconName(id: string): string {
        switch (id) {
        case "artix":
        case "arch": return "arch-symbolic";
        case "endeavouros": return "endeavouros-symbolic";
        case "cachyos": return "cachyos-symbolic";
        case "nixos": return "nixos-symbolic";
        case "fedora": return "fedora-symbolic";
        case "linuxmint":
        case "ubuntu":
        case "zorin":
        case "popos": return "ubuntu-symbolic";
        case "debian":
        case "raspbian":
        case "kali": return "debian-symbolic";
        case "funtoo":
        case "gentoo": return "gentoo-symbolic";
        default: return "linux-symbolic";
        }
    }

    readonly property string archSvg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 166.18749 166.187"><g transform="translate(-57.527313 -146.42741) matrix(0.8746356 0 0 0.8746356 14.730518 23.408954)"><path d="m 143.91698,140.65081 c -8.45709,20.73453 -13.55799,34.29734 -22.97385,54.41552 5.7731,6.11948 12.85931,13.24593 24.36729,21.29458 -12.37221,-5.09109 -20.81157,-10.20242 -27.11844,-15.50646 -12.0505,25.14523 -30.930177,60.96349 -69.243121,129.80406 30.112687,-17.38458 53.455511,-28.10236 75.209891,-32.19198 -0.93414,-4.01773 -1.46524,-8.36369 -1.42916,-12.89823 l 0.0357,-0.96469 c 0.47781,-19.2924 10.51371,-34.12825 22.40218,-33.12093 11.88848,1.00732 21.12927,17.4729 20.65146,36.76531 -0.0899,3.63022 -0.49934,7.12245 -1.21479,10.36146 21.51819,4.20934 44.61141,14.89968 74.31666,32.04906 -5.85729,-10.78369 -11.08544,-20.5044 -16.07812,-29.7624 -7.86429,-6.09535 -16.06714,-14.02847 -32.79938,-22.61656 11.50078,2.98839 19.73519,6.43619 26.15375,10.29 -50.76203,-94.51003 -54.87267,-107.06846 -72.2801,-147.91874 z" fill="${root._hex(MonitorStyle.onpc)}"/></g></svg>`
    readonly property string fedoraSvg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 448.00288 448.00288"><path d="M 0.0413,223.8 C 0.1219,100.2 100.3,0 224,0 347.7,0 448,100.3 448,224 448,347.7 347.8,447.9 224.1,448 H 50.93 C 22.84,448 0.0832,425.3 0.0416,397.2 H 0 V 223.8 Z M 342.6,160.7 c 0,-39.7 -35.6,-68.5 -73.2,-68.5 -34.9,0 -65.8,26.3 -70.1,59.9 -0.2,3.8 -0.4,5 -0.4,8.5 -0.1,21.1 0,42.8 -0.8,64.4 0.9,26.1 1,52.1 0,76.6 0,27.1 -19.4,45.5 -44.7,45.5 -25.3,0 -45.8,-20.2 -45.8,-45.5 0.5,-27.7 22.6,-45.3 48.5,-46.1 h 0.2 l 26.3,-0.2 V 218 l -26.3,0.2 c -47.1,-0.4 -84.58,36.5 -85.94,83.4 0,45.6 37.54,82.9 83.04,82.9 43,0 78.7,-33.6 82.6,-75.6 l 0.2,-53.5 32.6,-0.3 c 25.3,0.2 25,-37.8 -0.2,-37.3 l -32.4,0.3 c 0,-6.4 0.1,-12.8 0.1,-19.2 0.1,-12.7 0.1,-25.4 -0.1,-38.2 0.1,-16.5 15.8,-31.2 33.2,-31.2 17.5,0 35.9,8.7 35.9,31.2 0,3.2 -0.1,5.1 -0.3,6.3 -1.9,10.5 5.2,20.4 15.7,21.9 10.6,1.5 20.2,-6.1 21.2,-16.6 0.6,-4.2 0.7,-7.9 0.7,-11.6 z" fill="${root._hex(MonitorStyle.onpc)}"/></svg>`

    // 1. OS Card
    DynCard {
        id: osCard
        x: 0
        y: 0
        width: root.spanW(1, root.osEnd)
        height: root.height
        base: MonitorStyle.pc
        radii: MonitorStyle.radiusHero
        clip: true

        Accessible.name: Translation.tr("Operating system")

        RowLayout {
            anchors {
                fill: parent
                leftMargin: 34
                topMargin: 26
                rightMargin: 30
                bottomMargin: 24
            }
            spacing: 36

            Item {
                readonly property real side: Math.min(Math.max(60, (osCard.width - 64) * 0.30), 188)
                Layout.fillWidth: false
                Layout.fillHeight: false
                Layout.preferredWidth: side
                Layout.preferredHeight: side
                Layout.alignment: Qt.AlignVCenter

                Image {
                    anchors.fill: parent
                    visible: root.isArch || root.isFedora
                    source: root.isArch
                        ? "data:image/svg+xml;utf8," + encodeURIComponent(root.archSvg)
                        : root.isFedora
                        ? "data:image/svg+xml;utf8," + encodeURIComponent(root.fedoraSvg)
                        : ""
                    sourceSize: Qt.size(Math.round(parent.width * 2), Math.round(parent.height * 2))
                    fillMode: Image.PreserveAspectFit
                    cache: false
                    smooth: true
                    mipmap: true
                }

                CustomIcon {
                    anchors.centerIn: parent
                    visible: !root.isArch && !root.isFedora
                    source: root.distroIconName(root.osId)
                    // CustomIcon sets its own width and height, so implicit sizes are ignored.
                    width: Math.round(parent.width * 0.88)
                    height: width
                    colorize: true
                    color: MonitorStyle.onpc
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 0

                MText {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    Layout.rightMargin: 48
                    text: root.osName
                    size: 42
                    leading: 42 * 0.94
                    axes: MonitorStyle.axesWide
                    font.letterSpacing: 42 * -0.03
                    color: MonitorStyle.onpc
                    elide: Text.ElideRight
                }

                Item {
                    Layout.fillHeight: true
                }

                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    columns: 2
                    columnSpacing: 18
                    rowSpacing: 10

                    Repeater {
                        model: root.facts.length
                        delegate: ColumnLayout {
                            required property int index
                            readonly property var fact: root.facts[index]
                            Layout.fillWidth: true
                            Layout.fillHeight: false
                            spacing: 0

                            MText {
                                Layout.fillWidth: true
                                text: parent.fact?.label ?? ""
                                size: 14
                                leading: 18
                                axes: MonitorStyle.axesText
                                color: MonitorStyle.onpc
                            }
                            MText {
                                Layout.fillWidth: true
                                text: parent.fact?.value ?? MonitorFormat.dash
                                size: 18
                                leading: 24
                                axes: MonitorStyle.axesValue
                                color: MonitorStyle.onpc
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }

        IconButton {
            anchors { right: parent.right; rightMargin: 20; top: parent.top; topMargin: 20 }
            icon: "content_copy"
            iconSize: 20
            iconColor: MonitorStyle.onpc
            base: MonitorStyle.alpha(MonitorStyle.onpc, 0.18)
            label: Translation.tr("Copy summary")
            onClicked: MonitorSystem.copySummary()
        }
    }

    // 2. Shell Card
    DynCard {
        x: root.colX(root.osEnd)
        y: 0
        width: root.spanW(root.osEnd, root.shellEnd)
        height: root.height
        base: MonitorStyle.l1
        radii: MonitorStyle.radiusCard
        clip: true

        Accessible.name: Translation.tr("Shell")

        ColumnLayout {
            anchors {
                fill: parent
                leftMargin: 24
                topMargin: 22
                rightMargin: 24
                bottomMargin: 24
            }
            spacing: 0

            MText {
                Layout.fillWidth: true
                text: Translation.tr("Shell")
                size: 16
                leading: 22
                axes: MonitorStyle.axesStrong
            }

            Item { Layout.fillHeight: true }

            Image {
                Layout.fillWidth: false
                Layout.fillHeight: false
                Layout.preferredWidth: 116
                Layout.preferredHeight: 116
                source: Qt.resolvedUrl("../assets/ii-p3drovfx.png")
                sourceSize: Qt.size(232, 232)
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
            }

            Item { Layout.fillHeight: true }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: false
                spacing: 6

                MText {
                    Layout.fillWidth: true
                    text: "ii-p3drovfx"
                    size: 27
                    leading: 27 * 1.05
                    axes: MonitorStyle.axesWide
                    font.letterSpacing: 27 * -0.03
                    elide: Text.ElideRight
                }
                MText {
                    Layout.fillWidth: true
                    text: Translation.tr("Built on Quickshell")
                    size: 15
                    leading: 19
                    axes: MonitorStyle.axesText
                }
            }
        }
    }

    // 3. Uptime + Installed age stacked cards
    ColumnLayout {
        x: root.colX(root.shellEnd)
        y: 0
        width: root.spanW(root.shellEnd, root.columns + 1)
        height: root.height
        spacing: MonitorStyle.tight

        DynCard {
            Layout.fillWidth: true
            Layout.fillHeight: true
            base: MonitorStyle.l1
            radii: [MonitorStyle.radiusCard, MonitorStyle.radiusCard, 6, 6]

            ColumnLayout {
                anchors {
                    fill: parent
                    leftMargin: 24
                    topMargin: 16
                    rightMargin: 24
                    bottomMargin: 18
                }
                spacing: 0

                MText {
                    Layout.fillWidth: true
                    text: Translation.tr("Up for")
                    size: 16
                    leading: 22
                    axes: MonitorStyle.axesStrong
                }

                Item { Layout.fillHeight: true }

                Row {
                    spacing: 10

                    MLine {
                        text: root.upMinutes < 0 ? MonitorFormat.dash : root.upMinutes < 60 ? String(root.upMinutes) : String(Math.floor(root.upMinutes / 60))
                        unit: root.upMinutes < 0 ? "" : root.upMinutes < 60 ? Translation.tr("min") : Translation.tr("h")
                        size: 62
                        unitSize: 26
                        unitGap: 4
                    }
                    MLine {
                        visible: root.upMinutes >= 60
                        text: root.upMinutes >= 60 ? String(root.upMinutes % 60).padStart(2, "0") : ""
                        unit: root.upMinutes >= 60 ? Translation.tr("min") : ""
                        size: 62
                        unitSize: 26
                        unitGap: 4
                    }
                }
            }
        }

        DynCard {
            Layout.fillWidth: true
            Layout.fillHeight: true
            base: MonitorStyle.l1
            radii: [6, 6, MonitorStyle.radiusCard, MonitorStyle.radiusCard]

            ColumnLayout {
                anchors {
                    fill: parent
                    leftMargin: 24
                    topMargin: 16
                    rightMargin: 24
                    bottomMargin: 18
                }
                spacing: 0

                MText {
                    Layout.fillWidth: true
                    text: Translation.tr("Installed for")
                    size: 16
                    leading: 22
                    axes: MonitorStyle.axesStrong
                }

                Item { Layout.fillHeight: true }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    spacing: 8

                    MLine {
                        Layout.alignment: Qt.AlignBottom
                        text: MonitorSystem.ageDays >= 0 ? String(MonitorSystem.ageDays) : MonitorFormat.dash
                        unit: MonitorSystem.ageDays >= 0 ? Translation.tr("days") : ""
                        size: 62
                        unitSize: 26
                        unitGap: 4
                    }
                    Item { Layout.fillWidth: true }
                    MText {
                        visible: MonitorSystem.bornText.length > 0
                        Layout.alignment: Qt.AlignBottom
                        text: Translation.tr("Since") + "\n" + MonitorSystem.bornText
                        size: 14
                        leading: 17
                        axes: MonitorStyle.axesText
                        color: MonitorStyle.sub
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }
        }
    }
}
