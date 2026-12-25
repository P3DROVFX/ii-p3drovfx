import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.monitor
import qs.monitor.components
import "../MonitorShapes.js" as Shapes

/// The Services page: systemd services, startup items and logged-in users.
RowLayout {
    id: root
    spacing: 12

    readonly property string tab: MonitorStore.tab
    readonly property bool isSvc: root.tab === "services"
    readonly property bool isBoot: root.tab === "startup"
    readonly property bool isUsr: root.tab === "users"

    readonly property var rows: root.isSvc ? MonitorSystem.services : root.isBoot ? MonitorSystem.startup : MonitorSystem.users
    readonly property int rowHeight: root.isSvc ? 64 : root.isBoot ? 80 : 112
    readonly property int failedIndex: root.isSvc ? root.rows.findIndex(x => x.state === "fail") : -1

    // Second-click confirmation before terminating a user's session.
    property string confirmSession: ""
    onTabChanged: root.confirmSession = ""
    Timer {
        id: confirmReset
        interval: 4000
        onTriggered: root.confirmSession = ""
    }

    readonly property string headNumber: root.isSvc ? String(MonitorSystem.active)
        : root.isBoot ? MonitorFormat.f1(MonitorSystem.bootSeconds)
        : String(MonitorSystem.users.length)
    readonly property string headUnit: root.isBoot ? "s" : ""
    readonly property string headTitle: root.isSvc ? Translation.tr("active services")
        : root.isBoot ? Translation.tr("to boot")
        : Translation.tr("accounts in use")
    readonly property string headSubtitle: {
        if (root.isSvc) {
            const f = MonitorSystem.failed;
            return f === 0 ? Translation.tr("None failed.")
                : f === 1 ? Translation.tr("One failed to start.")
                : Translation.tr("%1 failed to start.").arg(f);
        }
        if (root.isBoot)
            return Translation.tr("Turn an item off and watch the time drop.");
        const ssh = MonitorSystem.users.filter(u => String(u.about ?? "").indexOf("SSH") >= 0).length;
        return ssh === 0 ? Translation.tr("None connected remotely.")
            : ssh === 1 ? Translation.tr("One of them connected via SSH.")
            : Translation.tr("%1 connected via SSH.").arg(ssh);
    }

    readonly property var bootBars: {
        const parts = MonitorSystem.bootParts ?? [];
        const max = Math.max(6, ...parts.map(x => x.seconds || 0));
        const names = {
            firmware: Translation.tr("Firmware"),
            loader: Translation.tr("Loader"),
            kernel: Translation.tr("Kernel"),
            userspace: Translation.tr("Boot apps")
        };
        const colors = {
            firmware: MonitorStyle.sc,
            loader: MonitorStyle.hst,
            kernel: MonitorStyle.tc,
            userspace: MonitorStyle.p
        };
        return parts.map(p => {
            const hasSec = p.seconds !== null && p.seconds !== undefined && !isNaN(p.seconds);
            return {
                label: names[p.id] ?? p.id,
                value: hasSec ? Translation.tr("%1 s").arg(MonitorFormat.f1(p.seconds)) : "",
                fraction: hasSec ? Math.min(1, Math.max(0, p.seconds / max)) : 0,
                color: colors[p.id] ?? MonitorStyle.p
            };
        });
    }

    function restartFailed(): void {
        for (const s of MonitorSystem.services) {
            if (s.state === "fail")
                MonitorSystem.act(s, "restart");
        }
    }

    function userValue(u: var): string {
        if (!u)
            return "";
        const hasCpu = u.cpu !== null && u.cpu !== undefined && !isNaN(u.cpu);
        const hasMem = u.mem !== null && u.mem !== undefined && !isNaN(u.mem);
        if (hasCpu && u.cpu > 0.05 && hasMem)
            return Translation.tr("%1 CPU · %2").arg(MonitorFormat.percent(u.cpu)).arg(MonitorFormat.text("mem", u.mem));
        if (hasMem && u.mem >= 1048576)
            return MonitorFormat.text("mem", u.mem);
        if (hasCpu && hasMem)
            return Translation.tr("%1 CPU · %2").arg(MonitorFormat.percent(u.cpu)).arg(MonitorFormat.text("mem", u.mem));
        return "";
    }

    function userShape(i: int): string {
        const cycle = ["cookie9", "clover", "sunny"];
        return MonitorStyle.shapes[cycle[i % cycle.length]];
    }

    // Summary card
    DynCard {
        id: summaryCard
        Layout.preferredWidth: 360
        Layout.fillWidth: false
        Layout.fillHeight: true
        radii: MonitorStyle.radiusCard
        base: MonitorStyle.l1
        clickable: false
        label: Translation.tr("Summary")

        ColumnLayout {
            anchors.fill: parent
            anchors.topMargin: 32
            anchors.leftMargin: 28
            anchors.rightMargin: 28
            anchors.bottomMargin: 28
            spacing: 0

            MLine {
                Layout.fillWidth: true
                Layout.leftMargin: -5
                text: root.headNumber
                unit: root.headUnit
                size: 176
                unitSize: 72
                unitGap: 6
            }

            MText {
                Layout.fillWidth: true
                Layout.topMargin: 28
                text: root.headTitle
                size: 38
                leading: 36
                axes: MonitorStyle.axesWide
                font.letterSpacing: 38 * -0.03
                wrapMode: Text.WordWrap
                elide: Text.ElideNone
                color: MonitorStyle.tx
            }

            MText {
                Layout.fillWidth: true
                Layout.topMargin: 12
                text: root.headSubtitle
                size: 18
                leading: 26
                axes: MonitorStyle.axesText
                wrapMode: Text.WordWrap
                elide: Text.ElideNone
                color: MonitorStyle.sub
            }

            Item {
                Layout.fillHeight: true
            }

            ColumnLayout {
                visible: root.isBoot && root.bootBars.length > 0
                Layout.fillWidth: true
                Layout.fillHeight: false
                spacing: 16

                Repeater {
                    model: root.bootBars.length
                    ColumnLayout {
                        id: barItem
                        required property int index
                        readonly property var part: root.bootBars[index] ?? null
                        Layout.fillWidth: true
                        Layout.fillHeight: false
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: false
                            spacing: 8

                            MText {
                                Layout.fillWidth: true
                                text: barItem.part ? barItem.part.label : ""
                                size: 15
                                axes: MonitorStyle.axesText
                                color: MonitorStyle.tx
                            }
                            MText {
                                Layout.fillWidth: false
                                text: barItem.part ? barItem.part.value : ""
                                size: 15
                                axes: MonitorStyle.axesValue
                                color: MonitorStyle.tx
                                tabular: true
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 28

                            Rectangle {
                                height: 28
                                radius: 14
                                width: Math.max(28, Math.round(parent.width * (barItem.part ? barItem.part.fraction : 0)))
                                color: barItem.part ? barItem.part.color : MonitorStyle.p

                                Behavior on width {
                                    enabled: !MonitorStyle.still
                                    NumberAnimation {
                                        duration: MonitorStyle.slow
                                        easing.type: Easing.OutBack
                                        easing.overshoot: 1.2
                                    }
                                }
                            }
                        }
                    }
                }
            }

            DynCard {
                visible: root.isSvc && MonitorSystem.failed > 0
                Layout.fillWidth: true
                Layout.preferredHeight: 52
                Layout.fillHeight: false
                radii: pressed ? 14 : 26
                base: MonitorStyle.p
                clickable: true
                label: Translation.tr("Restart what failed")
                onClicked: root.restartFailed()

                RowLayout {
                    anchors.centerIn: parent
                    spacing: 8

                    MaterialSymbol {
                        text: "restart_alt"
                        iconSize: 20
                        color: MonitorStyle.onp
                    }
                    MText {
                        text: Translation.tr("Restart what failed")
                        size: 15
                        axes: MonitorStyle.axesStrong
                        color: MonitorStyle.onp
                    }
                }
            }
        }
    }

    // List of services / startup items / users
    ListView {
        id: listView
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 3
        boundsBehavior: Flickable.StopAtBounds
        model: root.rows.length

        delegate: ServiceRow {
            id: rowItem
            required property int index
            readonly property var item: root.rows[index] ?? null
            readonly property bool isOn: root.isSvc ? (item?.state === "on") : root.isBoot ? !!item?.enabled : true
            readonly property bool isBad: root.isSvc && (item?.state === "fail")
            readonly property bool isMe: root.isUsr && !!item?.me
            readonly property bool hasSession: root.isUsr && !!item?.session && item.session.length > 0
            readonly property bool isConfirming: root.isUsr && rowItem.hasSession && root.confirmSession === item.session

            width: ListView.view.width
            height: root.rowHeight
            radii: Shapes.columnRadii(index, root.rows.length, root.failedIndex, root.rowHeight, MonitorStyle.radiusChart)
            bad: rowItem.isBad

            title: item?.name ?? ""
            subtitle: item?.about ?? ""
            subtitleColor: rowItem.isBad ? MonitorStyle.tx : MonitorStyle.sub
            icon: item?.icon ?? ""
            image: item?.image ?? ""
            shape: root.isUsr ? root.userShape(index)
                : rowItem.isBad ? MonitorStyle.shapes.burst
                : rowItem.isOn ? MonitorSystem.shapeFor(index)
                : MonitorStyle.shapes.circle
            badgeColor: root.isUsr ? (rowItem.isMe ? MonitorStyle.p : MonitorStyle.sc)
                : rowItem.isBad ? MonitorStyle.er
                : rowItem.isOn ? MonitorStyle.sc
                : MonitorStyle.l2
            badgeIconColor: root.isUsr ? (rowItem.isMe ? MonitorStyle.onp : MonitorStyle.onsc)
                : rowItem.isBad ? MonitorStyle.erc
                : rowItem.isOn ? MonitorStyle.onsc
                : MonitorStyle.sub

            valueText: {
                if (!item)
                    return "";
                if (root.isSvc) {
                    if (item.state === "on")
                        return item.memory !== null && item.memory !== undefined ? MonitorFormat.text("mem", item.memory) : "";
                    if (item.state === "fail")
                        return "";
                    return Translation.tr("stopped");
                }
                if (root.isBoot) {
                    return item.seconds !== null && item.seconds !== undefined
                        ? Translation.tr("%1 s").arg(MonitorFormat.f1(item.seconds))
                        : "";
                }
                return root.userValue(item);
            }

            hasAction: root.isSvc || (root.isUsr && rowItem.hasSession)
            actionIcon: root.isUsr ? "logout" : "restart_alt"
            actionLabel: root.isUsr
                ? Translation.tr("End session of %1").arg(item?.name ?? "")
                : Translation.tr("Restart %1").arg(item?.name ?? "")
            confirming: rowItem.isConfirming
            confirmText: Translation.tr("Confirm")
            confirmLabel: Translation.tr("Click again to confirm")
            onActionClicked: {
                if (!item)
                    return;
                if (root.isSvc) {
                    MonitorSystem.act(item, "restart");
                } else if (root.isUsr && rowItem.hasSession) {
                    if (root.confirmSession === item.session) {
                        confirmReset.stop();
                        root.confirmSession = "";
                        MonitorSystem.endSession(item);
                    } else {
                        root.confirmSession = item.session;
                        confirmReset.restart();
                    }
                }
            }

            hasSwitch: root.isSvc || root.isBoot
            checked: rowItem.isOn
            switchLabel: root.isBoot
                ? Translation.tr("Start %1 with the system").arg(item?.name ?? "")
                : (rowItem.isOn ? Translation.tr("Turn off %1") : Translation.tr("Turn on %1")).arg(item?.name ?? "")
            onSwitched: on => {
                if (!item)
                    return;
                if (root.isSvc)
                    MonitorSystem.act(item, on ? "start" : "stop");
                else if (root.isBoot)
                    MonitorSystem.setStartup(item, on);
            }
        }
    }
}
