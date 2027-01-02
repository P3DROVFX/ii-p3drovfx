pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Notifications
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Read-only notification list for the lock screen.
 * Strictly display-only: no actions, no dismissal, no mouse handling,
 * so the lock surface keeps forcing focus on the password box.
 */
ColumnLayout {
    id: root

    readonly property var conf: Config.options.lock.notifications
    readonly property string criticalUrgency: NotificationUrgency.Critical.toString()
    // An embedded list always reads down from the heading. Its width belongs
    // to the card. Filtering, zoom, critical exceptions and overflow are shared.
    property real embeddedWidth: 0
    readonly property bool embedded: embeddedWidth > 0
    // False where a lock style draws `displayItems` itself (LockInbox.qml).
    property bool drawn: true
    readonly property bool onTop: embedded || !drawn || conf.position.startsWith("top")
    readonly property bool onLeft: embedded || conf.position.endsWith("left")
    readonly property real zoom: conf.zoomPercent / 100

    property double lockTime: 0
    // The Loader in LockSurface activates when the session gets locked
    Component.onCompleted: lockTime = Date.now()

    // Example notifications drawn instead of the real ones (the Settings preview):
    // they pass the same rules, minus "only since lock", which they would always fail.
    property var sampleList: null
    readonly property var filtered: (root.sampleList ?? Notifications.list).filter(notif => {
        if (!root.sampleList && conf.onlySinceLock && notif.time < root.lockTime)
            return false;
        if (conf.filters.skipTransient && notif.isTransient)
            return false;
        if (conf.filters.skipLowUrgency && notif.urgency === NotificationUrgency.Low.toString())
            return false;
        const appName = notif.appName.toLowerCase();
        if (conf.neverShowApps.some(app => app.toLowerCase() === appName))
            return false;
        if (conf.defaultPolicy === "hide" && !conf.alwaysShowApps.some(app => app.toLowerCase() === appName))
            return false;
        return true;
    }).sort((a, b) => {
        if (Notifications.importanceEnabled) {
            const rankDiff = Notifications.sectionRank(a.section) - Notifications.sectionRank(b.section);
            if (rankDiff !== 0)
                return rankDiff;
        }
        return b.time - a.time;
    })

    // Notifications rendered with full content: everything in "full" mode,
    // otherwise only critical ones when the override allows them through
    readonly property var fullyShown: {
        if (conf.privacy === "full")
            return filtered.slice(0, conf.maxShown);
        if (conf.filters.criticalOverride === "full")
            return filtered.filter(n => n.urgency === root.criticalUrgency).slice(0, conf.maxShown);
        return [];
    }
    readonly property var redactedRest: filtered.filter(n => !fullyShown.includes(n))
    readonly property var redactedGroups: {
        if (conf.privacy !== "redacted")
            return [];
        const groups = [];
        redactedRest.forEach(notif => {
            let group = groups.find(g => g.appName === notif.appName);
            if (!group) {
                group = {
                    appName: notif.appName,
                    appIcon: notif.appIcon,
                    time: 0,
                    count: 0
                };
                groups.push(group);
            }
            group.count += 1;
            group.time = Math.max(group.time, notif.time);
        });
        return groups.slice(0, Math.max(0, conf.maxShown - fullyShown.length));
    }
    readonly property int overflowCount: {
        if (conf.privacy === "full")
            return filtered.length - fullyShown.length;
        if (conf.privacy === "redacted")
            return redactedRest.filter(n => !redactedGroups.some(g => g.appName === n.appName)).length;
        return 0; // The count pill already covers every remaining notification
    }

    // Flat, ordered list of everything to render. Newest sits closest to the
    // screen edge: stacking is newest-first on top, flipped when on the bottom
    readonly property var displayItems: {
        const items = fullyShown.map(notif => ({
            kind: "full",
            notif: notif
        }));
        redactedGroups.forEach(group => items.push({
            kind: "redacted",
            group: group
        }));
        if (conf.privacy === "countOnly" && redactedRest.length > 0)
            items.push({
                kind: "countPill"
            });
        if (overflowCount > 0)
            items.push({
                kind: "overflow"
            });
        return onTop ? items : items.reverse();
    }

    width: embedded ? embeddedWidth : 380 * zoom
    spacing: embedded ? 3 : 8
    visible: filtered.length > 0

    Repeater {
        model: root.drawn ? root.displayItems : []
        delegate: Loader {
            id: itemLoader
            required property var modelData
            readonly property bool isCard: modelData.kind === "full" || modelData.kind === "redacted"

            Layout.fillWidth: isCard
            Layout.minimumWidth: 0
            Layout.maximumWidth: root.width
            Layout.alignment: root.embedded && !isCard ? Qt.AlignHCenter : root.onLeft ? Qt.AlignLeft : Qt.AlignRight
            Layout.leftMargin: (!isCard && !root.embedded && root.onLeft) ? 10 : 0
            Layout.rightMargin: (!isCard && !root.onLeft) ? 10 : 0
            sourceComponent: {
                switch (itemLoader.modelData.kind) {
                case "full":
                    return fullComponent;
                case "redacted":
                    return redactedComponent;
                case "countPill":
                    return pillComponent;
                default:
                    return overflowComponent;
                }
            }

            Component {
                id: fullComponent
                FullCard {
                    notif: itemLoader.modelData.notif
                }
            }
            Component {
                id: redactedComponent
                RedactedCard {
                    group: itemLoader.modelData.group
                }
            }
            Component {
                id: pillComponent
                CountPill {}
            }
            Component {
                id: overflowComponent
                StyledText {
                    text: Translation.tr("+%1 more").arg(root.overflowCount)
                    font.pixelSize: Appearance.font.pixelSize.small * root.zoom
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }
        }
    }

    readonly property real inset: (embedded ? 6 : 10) * zoom

    component Card: Rectangle {
        radius: Appearance.rounding.normal * root.zoom
        color: root.embedded ? "transparent" : ColorUtils.transparentize(Appearance.m3colors.m3surfaceContainer, 0.08)
    }

    component FullCard: Card {
        id: fullCard
        required property var notif

        implicitHeight: fullCardRow.implicitHeight + 2 * root.inset

        RowLayout {
            id: fullCardRow
            anchors {
                fill: parent
                margins: root.inset
            }
            spacing: 10 * root.zoom

            NotificationAppIcon {
                Layout.alignment: Qt.AlignTop
                implicitSize: (root.embedded ? 32 : 38) * root.zoom
                appIcon: fullCard.notif.appIcon
                summary: fullCard.notif.summary
                image: fullCard.notif.image
                urgency: fullCard.notif.urgency === root.criticalUrgency ? NotificationUrgency.Critical : NotificationUrgency.Normal
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2 * root.zoom

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6 * root.zoom

                    StyledText {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: fullCard.notif.appName
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.smaller * root.zoom
                        color: Appearance.colors.colOnSurfaceVariant
                    }
                    StyledText {
                        text: NotificationUtils.getFriendlyNotifTimeString(fullCard.notif.time)
                        font.pixelSize: Appearance.font.pixelSize.smaller * root.zoom
                        color: Appearance.colors.colOnSurfaceVariant
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: fullCard.notif.summary
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.weight: Font.Medium
                    font.pixelSize: Appearance.font.pixelSize.small * root.zoom
                    color: Appearance.colors.colOnLayer1
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: fullCard.notif.body
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    elide: Text.ElideRight
                    maximumLineCount: 2
                    font.pixelSize: Appearance.font.pixelSize.smaller * root.zoom
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }
        }
    }

    component RedactedCard: Card {
        id: redactedCard
        required property var group

        implicitHeight: redactedCardRow.implicitHeight + 2 * root.inset

        RowLayout {
            id: redactedCardRow
            anchors {
                fill: parent
                margins: root.inset
            }
            spacing: 10 * root.zoom

            NotificationAppIcon {
                implicitSize: (root.embedded ? 32 : 38) * root.zoom
                appIcon: redactedCard.group.appIcon
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2 * root.zoom

                StyledText {
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: redactedCard.group.appName
                    elide: Text.ElideRight
                    font.weight: Font.Medium
                    font.pixelSize: Appearance.font.pixelSize.small * root.zoom
                    color: Appearance.colors.colOnLayer1
                }
                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: redactedCard.group.count === 1 ? Translation.tr("1 new notification") : Translation.tr("%1 new notifications").arg(redactedCard.group.count)
                    font.pixelSize: Appearance.font.pixelSize.smaller * root.zoom
                    color: Appearance.colors.colOnSurfaceVariant
                }
            }
        }
    }

    component CountPill: Card {
        implicitWidth: Math.min(root.width, pillRow.implicitWidth + 28 * root.zoom)
        implicitHeight: pillRow.implicitHeight + 14 * root.zoom
        radius: Appearance.rounding.full

        RowLayout {
            id: pillRow
            anchors.centerIn: parent
            width: Math.min(parent.width, implicitWidth)
            spacing: 6 * root.zoom

            MaterialSymbol {
                fill: 1
                text: "notifications"
                iconSize: Appearance.font.pixelSize.huge * root.zoom
                color: Appearance.colors.colOnSurfaceVariant
            }
            StyledText {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                elide: Text.ElideRight
                text: !root.embedded ? root.redactedRest.length
                    : root.redactedRest.length === 1 ? Translation.tr("1 new notification")
                    : Translation.tr("%1 new notifications").arg(root.redactedRest.length)
                font.weight: Font.Medium
                font.pixelSize: Appearance.font.pixelSize.small * root.zoom
                color: Appearance.colors.colOnLayer1
            }
        }
    }
}
