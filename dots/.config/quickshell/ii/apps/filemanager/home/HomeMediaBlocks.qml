pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import ".."
import "../views"
import "../FileManagerFormat.js" as Fmt

/**
 * Phase 8B Media & Phone Bento Blocks matching Home.tsx:
 *   - "gallery": M3E multi-browse hover-expanding photo carousel
 *   - "phone":   Device bezel frame with real KDE Connect / iiLink / MTP data
 *   - "memory":  Full-bleed photo card with Cookie9Sided inset photo
 *
 * Mounts only the active sub-block via Loader to minimize idle RAM.
 */
Item {
    id: root

    required property var store
    property int paneIndex: 0
    required property string blockId
    property string blockSize: "M"
    property var mediaData: null

    Loader {
        anchors.fill: parent
        sourceComponent: {
            if (root.blockId === "gallery") return compGallery;
            if (root.blockId === "phone") return compPhone;
            return compMemory;
        }
    }

    // ═════════════════════════════════════════════════════════════════════
    // 5. GALLERY — M3E Multi-Browse Hover-Expanding Carousel
    // ═════════════════════════════════════════════════════════════════════
    Component {
        id: compGallery

        Rectangle {
            id: galRoot
            readonly property var gal: root.mediaData?.gallery ?? ({ totalImages: 0, items: [] })
            readonly property int maxPhotos: root.blockSize === "S" ? 4 : 6
            readonly property var photos: (gal.items ?? []).slice(0, maxPhotos)
            readonly property int totalCount: Number(gal.totalImages ?? 0)
            readonly property string picturesDir: String(root.mediaData?.picturesDir ?? (root.store.homePath + "/Pictures"))

            radius: 28
            color: FileManagerStyle.colSurfaceContainer
            clip: true

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true

                    Row {
                        Layout.fillWidth: true
                        spacing: 8

                        StyledText {
                            anchors.baseline: galCountTxt.baseline
                            text: Translation.tr("Gallery")
                            font.pixelSize: 15
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesRound
                            color: FileManagerStyle.colOnSurface
                        }

                        StyledText {
                            id: galCountTxt
                            visible: galRoot.totalCount > 0
                            text: String(galRoot.totalCount)
                            font.family: FileManagerStyle.fontDigits
                            font.pixelSize: 18
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesDigits
                            color: FileManagerStyle.colSubtext
                        }
                    }

                    RippleButton {
                        implicitHeight: 30
                        implicitWidth: seeAllRow.implicitWidth + 18
                        buttonRadius: 15
                        padding: 0
                        colBackground: "transparent"
                        colBackgroundHover: Qt.alpha(FileManagerStyle.colPrimary, 0.12)
                        onClicked: root.store.navigate(galRoot.picturesDir, root.paneIndex)

                        contentItem: Item {
                            anchors.fill: parent
                            Row {
                                id: seeAllRow
                                anchors.centerIn: parent
                                spacing: 2
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Translation.tr("See all")
                                    font.pixelSize: 12
                                    font.weight: Font.Bold
                                    color: FileManagerStyle.colPrimary
                                }
                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "chevron_right"
                                    iconSize: 17
                                    color: FileManagerStyle.colPrimary
                                }
                            }
                        }
                    }
                }

                // Empty state when Pictures has no photos
                Column {
                    visible: galRoot.photos.length === 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.alignment: Qt.AlignCenter
                    spacing: 6

                    MaterialSymbol {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "photo_library"
                        iconSize: 28
                        color: FileManagerStyle.colSubtext
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Translation.tr("No photos in Pictures yet")
                        font.pixelSize: 13
                        color: FileManagerStyle.colSubtext
                    }
                }

                // Multi-browse responsive carousel
                Item {
                    id: carousel
                    visible: galRoot.photos.length > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    property int hotIndex: 0
                    readonly property var weights: [3.2, 1.9, 1.2, 0.8, 0.55, 0.4]
                    readonly property real gap: 8

                    readonly property var tileGeoms: {
                        const n = galRoot.photos.length;
                        if (n === 0 || width <= 0)
                            return [];
                        const wList = [];
                        let sum = 0;
                        for (let i = 0; i < n; i++) {
                            const rank = (i - carousel.hotIndex + n) % n;
                            const wt = carousel.weights[Math.min(rank, carousel.weights.length - 1)];
                            wList.push({ wt: wt, rank: rank });
                            sum += wt;
                        }
                        const avail = Math.max(40, width - carousel.gap * (n - 1));
                        const out = [];
                        let curX = 0;
                        for (let i = 0; i < n; i++) {
                            const tw = (i === n - 1)
                                ? Math.max(24, Math.round(width - curX))
                                : Math.max(24, Math.round(avail * (wList[i].wt / sum)));
                            out.push({ x: curX, w: tw, rank: wList[i].rank });
                            curX += tw + carousel.gap;
                        }
                        return out;
                    }

                    HoverHandler {
                        onHoveredChanged: {
                            if (!hovered)
                                carousel.hotIndex = 0;
                        }
                    }

                    Repeater {
                        model: galRoot.photos

                        delegate: ClippingRectangle {
                            id: galTile
                            required property var modelData
                            required property int index

                            readonly property var geom: (index < carousel.tileGeoms.length)
                                ? carousel.tileGeoms[index]
                                : ({ x: 0, w: 60, rank: index })
                            readonly property bool isHot: geom.rank === 0
                            readonly property string cachedThumb: {
                                void FileManagerService.thumbRev;
                                return FileManagerService.thumbFor(modelData?.path ?? "");
                            }

                            x: geom.x
                            y: 0
                            width: geom.w
                            height: carousel.height
                            radius: 24
                            color: FileManagerStyle.colSurfaceHigh

                            Behavior on x {
                                enabled: !FileManagerStyle.reducedMotion
                                animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
                            }
                            Behavior on width {
                                enabled: !FileManagerStyle.reducedMotion
                                animation: FileManagerStyle.motionDefault.numberAnimation.createObject(this)
                            }

                            Image {
                                anchors.fill: parent
                                source: galTile.cachedThumb.length > 0
                                    ? ("file://" + galTile.cachedThumb)
                                    : ("file://" + String(galTile.modelData?.path ?? ""))
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: false
                                sourceSize: Qt.size(320, 320)
                            }

                            // Bottom gradient caption (visible on focused tile)
                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: Math.min(parent.height * 0.65, 86)
                                opacity: galTile.isHot ? 1.0 : 0.0

                                Behavior on opacity {
                                    enabled: !FileManagerStyle.reducedMotion
                                    NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
                                }

                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: "transparent" }
                                    GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.72) }
                                }

                                Column {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 14
                                    spacing: 1

                                    StyledText {
                                        width: parent.width
                                        elide: Text.ElideRight
                                        text: String(galTile.modelData?.name ?? "").replace(/\.[^.]+$/, "")
                                        font.pixelSize: 14
                                        font.weight: Font.Bold
                                        font.variableAxes: FileManagerStyle.axesRound
                                        color: "#ffffff"
                                    }
                                    StyledText {
                                        width: parent.width
                                        elide: Text.ElideRight
                                        text: Fmt.fmtAgo(galTile.modelData?.mtime ?? 0)
                                        font.pixelSize: 12
                                        color: Qt.rgba(1, 1, 1, 0.82)
                                    }
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: carousel.hotIndex = galTile.index
                                onClicked: {
                                    const p = String(galTile.modelData?.path ?? "");
                                    const sl = p.lastIndexOf("/");
                                    if (sl > 0) {
                                        root.store.navigate(p.slice(0, sl), root.paneIndex);
                                        root.store.setSel([p], p, root.paneIndex);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ═════════════════════════════════════════════════════════════════════
    // 6. PHONE — Device Bezel Frame + Real KDE Connect / iiLink / MTP
    // ═════════════════════════════════════════════════════════════════════
    Component {
        id: compPhone

        Rectangle {
            id: phoneRoot
            property var overridePhone: null
            readonly property var phone: overridePhone || root.mediaData?.phone || ({})
            readonly property bool paired: !!phone.paired
            readonly property bool connected: !!phone.connected
            readonly property bool reachable: !!phone.reachable
            readonly property int battery: Number(phone.battery ?? -1)
            readonly property bool charging: !!phone.charging
            readonly property string deviceName: String(phone.deviceName ?? "")
            readonly property string receivedDir: String(phone.receivedDir ?? (root.store.homePath + "/Downloads"))
            readonly property string browseDir: String(phone.browseDir ?? "")
            readonly property var files: Array.isArray(phone.files) ? phone.files : []

            property bool mountingSftp: false
            property string savingItemId: ""
            property int _thumbPollCount: 0

            Timer {
                id: phoneThumbTimer
                interval: 650
                repeat: false
                running: !!phoneRoot.phone?.needsThumbRefresh && phoneRoot._thumbPollCount < 4
                onTriggered: {
                    phoneRoot._thumbPollCount += 1;
                    FileManagerService.loadPhoneOnly(res => {
                        if (res && res.ok && res.phone)
                            phoneRoot.overridePhone = res.phone;
                    });
                }
            }

            radius: 28
            color: FileManagerStyle.colTertiaryContainer
            clip: true

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 20
                spacing: 0
                // Top header
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: Translation.tr("SHARED FROM YOUR PHONE")
                            font.pixelSize: 10
                            font.weight: Font.Bold
                            font.variableAxes: FileManagerStyle.axesCaption
                            color: Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.75)
                        }

                        StyledText {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: phoneRoot.deviceName.length > 0
                                ? phoneRoot.deviceName
                                : Translation.tr("No phone paired")
                            font.family: FileManagerStyle.fontTitle
                            font.pixelSize: phoneRoot.width < 320 ? 18 : 22
                            font.variableAxes: FileManagerStyle.axesDisplay
                            color: FileManagerStyle.colOnTertiaryContainer
                        }
                    }

                    Rectangle {
                        visible: phoneRoot.connected || phoneRoot.paired
                        implicitHeight: 28
                        implicitWidth: statusPillRow.implicitWidth + 18
                        radius: 14
                        color: Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.12)

                        Row {
                            id: statusPillRow
                            anchors.centerIn: parent
                            spacing: 5

                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: phoneRoot.reachable ? "wifi" : "wifi_off"
                                iconSize: 15
                                color: FileManagerStyle.colOnTertiaryContainer
                                opacity: phoneRoot.reachable ? 1.0 : 0.65
                            }

                            MaterialSymbol {
                                visible: phoneRoot.battery >= 0
                                anchors.verticalCenter: parent.verticalCenter
                                text: phoneRoot.charging ? "battery_charging_full" : "battery_5_bar"
                                iconSize: 15
                                color: FileManagerStyle.colOnTertiaryContainer
                            }

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: phoneRoot.battery >= 0
                                    ? `${phoneRoot.battery}%`
                                    : (phoneRoot.reachable ? Translation.tr("Online") : Translation.tr("Offline"))
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: FileManagerStyle.colOnTertiaryContainer
                            }
                        }
                    }
                }

                // Device bezel frame
                Rectangle {
                    Layout.topMargin: 14
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: 34
                    color: FileManagerStyle.colSurfaceLowest
                    clip: true

                    // Camera punch-hole
                    Rectangle {
                        anchors.top: parent.top
                        anchors.topMargin: 10
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 14
                        height: 14
                        radius: 7
                        color: FileManagerStyle.colOnSurface
                        opacity: 0.85
                    }

                    // Status bar clock
                    StyledText {
                        anchors.top: parent.top
                        anchors.topMargin: 11
                        anchors.left: parent.left
                        anchors.leftMargin: 18
                        text: Qt.formatTime(new Date(), "hh:mm")
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesCondensed
                        color: FileManagerStyle.colOnSurface
                        opacity: 0.7
                    }

                    // Honest empty / disconnected state inside phone screen
                    Column {
                        visible: phoneRoot.files.length === 0
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: 8
                        width: parent.width - 32
                        spacing: 6

                        MaterialSymbol {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: phoneRoot.connected ? "phonelink_ring" : "smartphone"
                            iconSize: 28
                            color: FileManagerStyle.colSubtext
                        }

                        StyledText {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: phoneRoot.connected
                                ? Translation.tr("No received files yet")
                                : Translation.tr("Pair a phone via KDE Connect or iiLink")
                            font.pixelSize: 12
                            color: FileManagerStyle.colSubtext
                        }
                    }

                    // Received files grouped list (clipped concentrically inside the 34px bezel)
                    ClippingRectangle {
                        visible: phoneRoot.files.length > 0
                        anchors.fill: parent
                        anchors.topMargin: 30
                        anchors.leftMargin: 10
                        anchors.rightMargin: 10
                        anchors.bottomMargin: 10
                        radius: 24
                        color: "transparent"

                        Flickable {
                            anchors.fill: parent
                            contentWidth: width
                            contentHeight: phoneFilesCol.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            clip: false
                        ColumnLayout {
                            id: phoneFilesCol
                            width: parent.width
                            spacing: 6

                            Repeater {
                                model: phoneRoot.files

                                delegate: Rectangle {
                                    id: pfRow
                                    required property var modelData
                                    required property int index
                                    readonly property bool isFirst: index === 0
                                    readonly property bool isLast: index === phoneRoot.files.length - 1

                                    Layout.fillWidth: true
                                    implicitHeight: 56
                                    topLeftRadius: isFirst ? 22 : 8
                                    topRightRadius: topLeftRadius
                                    bottomLeftRadius: isLast ? 22 : 8
                                    bottomRightRadius: bottomLeftRadius
                                    color: pfMa.containsMouse
                                        ? FileManagerStyle.colSurfaceHighest
                                        : FileManagerStyle.colSurfaceHigh

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 6
                                        anchors.rightMargin: 10
                                        spacing: 10

                                        Item {
                                            id: pfThumbWrap
                                            Layout.preferredWidth: 44
                                            Layout.preferredHeight: 44

                                            readonly property string remoteThumb: String(pfRow.modelData?.thumbPath ?? "")

                                            ClippingRectangle {
                                                visible: pfThumbWrap.remoteThumb.length > 0
                                                anchors.fill: parent
                                                radius: 14
                                                color: FileManagerStyle.colSurfaceHighest

                                                Image {
                                                    anchors.fill: parent
                                                    source: pfThumbWrap.remoteThumb.length > 0 ? ("file://" + pfThumbWrap.remoteThumb) : ""
                                                    fillMode: Image.PreserveAspectCrop
                                                    asynchronous: true
                                                    cache: false
                                                    sourceSize: Qt.size(128, 128)
                                                }
                                                Rectangle {
                                                    visible: String(pfRow.modelData?.kind ?? "") === "video"
                                                    anchors.centerIn: parent
                                                    width: 20
                                                    height: 20
                                                    radius: 8
                                                    color: Qt.rgba(0, 0, 0, 0.55)
                                                    MaterialSymbol {
                                                        anchors.centerIn: parent
                                                        text: "play_arrow"
                                                        fill: 1
                                                        iconSize: 13
                                                        color: "#ffffff"
                                                    }
                                                }
                                            }

                                            FileThumb {
                                                visible: pfThumbWrap.remoteThumb.length === 0
                                                anchors.fill: parent
                                                thumbBucket: 128
                                                radius: 14
                                            }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1

                                            StyledText {
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                                text: String(pfRow.modelData?.name ?? "")
                                                font.pixelSize: 13
                                                font.weight: Font.DemiBold
                                                color: FileManagerStyle.colOnSurface
                                            }
                                            StyledText {
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                                text: `${Fmt.fmtAgo(pfRow.modelData?.mtime ?? 0)} · ${Fmt.fmtSize(pfRow.modelData?.size ?? 0, 0)}`
                                                font.pixelSize: 11
                                                color: FileManagerStyle.colSubtext
                                            }
                                        }

                                        Rectangle {
                                            visible: pfRow.isFirst
                                            width: 8
                                            height: 8
                                            radius: 4
                                            color: FileManagerStyle.colTertiary
                                        }
                                    }

                                    MouseArea {
                                        id: pfMa
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            const p = String(pfRow.modelData?.path ?? "");
                                            if (p.length > 0) {
                                                const sl = p.lastIndexOf("/");
                                                if (sl > 0) {
                                                    root.store.navigate(p.slice(0, sl), root.paneIndex);
                                                    root.store.setSel([p], p, root.paneIndex);
                                                }
                                                return;
                                            }
                                            const sid = String(pfRow.modelData?.id ?? "");
                                            if (pfRow.modelData?.phoneItem && sid.length > 0 && phoneRoot.savingItemId === "") {
                                                phoneRoot.savingItemId = sid;
                                                const fname = String(pfRow.modelData?.name ?? "file");
                                                FileManagerService.savePhoneMedia(sid, res => {
                                                    phoneRoot.savingItemId = "";
                                                    if (res && res.ok) {
                                                        const destDir = String(res.folderPath || phoneRoot.receivedDir);
                                                        root.store.showToast(
                                                            Translation.tr("Saved %1 to Pictures/Phone").arg(fname),
                                                            "smartphone", "", null
                                                        );
                                                        root.store.navigate(destDir, root.paneIndex);
                                                        if (res.savedPath)
                                                            root.store.setSel([String(res.savedPath)], String(res.savedPath), root.paneIndex);
                                                    } else {
                                                        root.store.showToast(
                                                            String(res?.error || Translation.tr("Could not fetch file from phone")),
                                                            "error", "", null
                                                        );
                                                    }
                                                });
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    }
                }

                // Bottom actions
                RowLayout {
                    Layout.topMargin: 12
                    Layout.fillWidth: true
                    spacing: 8

                    RippleButton {
                        Layout.fillWidth: true
                        implicitHeight: 40
                        buttonRadius: 20
                        padding: 0
                        colBackground: FileManagerStyle.colOnTertiaryContainer
                        colBackgroundHover: ColorUtils.mix(FileManagerStyle.colOnTertiaryContainer, FileManagerStyle.colTertiaryContainer, 0.90)
                        onClicked: root.store.navigate(phoneRoot.receivedDir, root.paneIndex)

                        contentItem: Item {
                            anchors.fill: parent
                            Row {
                                anchors.centerIn: parent
                                spacing: 6
                                MaterialSymbol {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "folder_open"
                                    iconSize: 18
                                    color: FileManagerStyle.colTertiaryContainer
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: Translation.tr("Open folder")
                                    font.pixelSize: 13
                                    font.weight: Font.Bold
                                    color: FileManagerStyle.colTertiaryContainer
                                }
                            }
                        }
                    }

                    RippleButton {
                        implicitWidth: 40
                        implicitHeight: 40
                        buttonRadius: 14
                        padding: 0
                        enabled: !phoneRoot.mountingSftp
                        colBackground: Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.14)
                        colBackgroundHover: Qt.alpha(FileManagerStyle.colOnTertiaryContainer, 0.22)
                        onClicked: {
                            if (phoneRoot.browseDir.length > 0) {
                                root.store.navigate(phoneRoot.browseDir, root.paneIndex);
                                return;
                            }
                            if (phoneRoot.phone?.canMountIiFiles) {
                                phoneRoot.mountingSftp = true;
                                FileManagerService.mountIiLinkFiles(res => {
                                    phoneRoot.mountingSftp = false;
                                    if (res && res.ok && res.mountPoint) {
                                        FileManagerService.loadRoots(null);
                                        root.store.navigate(String(res.mountPoint), root.paneIndex);
                                    } else if (res && res.ok && res.openedExternally) {
                                        root.store.showToast(Translation.tr("Mounted phone storage"), "smartphone", "", null);
                                    } else {
                                        root.store.showToast(
                                            String(res?.error || Translation.tr("Could not mount phone storage")),
                                            "smartphone", "", null
                                        );
                                    }
                                });
                                return;
                            }
                            if (phoneRoot.phone?.canMountSftp && phoneRoot.phone?.deviceId) {
                                phoneRoot.mountingSftp = true;
                                FileManagerService.mountPhoneSftp(String(phoneRoot.phone.deviceId), res => {
                                    phoneRoot.mountingSftp = false;
                                    if (res && res.ok && res.mountPoint) {
                                        FileManagerService.loadRoots(null);
                                        root.store.navigate(String(res.mountPoint), root.paneIndex);
                                    } else {
                                        root.store.showToast(
                                            String(res?.error || Translation.tr("Could not mount phone storage")),
                                            "smartphone", "", null
                                        );
                                    }
                                });
                                return;
                            }
                            root.store.showToast(
                                phoneRoot.connected
                                    ? Translation.tr("Phone is offline or SFTP is unavailable")
                                    : Translation.tr("No phone connected to browse"),
                                "smartphone", "", null
                            );
                        }
                        contentItem: MaterialSymbol {
                            anchors.centerIn: parent
                            text: phoneRoot.mountingSftp ? "sync" : "smartphone"
                            iconSize: 19
                            color: FileManagerStyle.colOnTertiaryContainer
                        }

                        StyledToolTip {
                            text: phoneRoot.deviceName.length > 0
                                ? Translation.tr("Browse %1").arg(phoneRoot.deviceName)
                                : Translation.tr("Browse device")
                        }
                    }
                }
            }
        }
    }

    // ═════════════════════════════════════════════════════════════════════
    // 7. MEMORY — Full-Bleed Photo + Cookie9Sided Inset Photo
    // ═════════════════════════════════════════════════════════════════════
    Component {
        id: compMemory

        Item {
            id: memWrap
            readonly property var mem: root.mediaData?.memory ?? ({ hasMemory: false })
            readonly property bool hasMem: !!mem.hasMemory && String(mem.coverPath ?? "").length > 0

            // Empty fallback when Pictures has no photos
            Rectangle {
                visible: !memWrap.hasMem
                anchors.fill: parent
                radius: 28
                color: FileManagerStyle.colSurfaceContainer

                Column {
                    anchors.centerIn: parent
                    spacing: 6
                    MaterialSymbol {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "photo_library"
                        iconSize: 28
                        color: FileManagerStyle.colSubtext
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Translation.tr("No memories in Pictures yet")
                        font.pixelSize: 13
                        color: FileManagerStyle.colSubtext
                    }
                }
            }

            // Full-bleed photo card
            ClippingRectangle {
                visible: memWrap.hasMem
                anchors.fill: parent
                radius: 28
                color: FileManagerStyle.colSurfaceHigh

                Image {
                    anchors.fill: parent
                    source: memWrap.hasMem ? ("file://" + String(memWrap.mem.coverPath)) : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                    sourceSize: Qt.size(512, 512)
                }

                // Bottom gradient scrim
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 0.55; color: Qt.rgba(0, 0, 0, 0.14) }
                        GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.82) }
                    }
                }

                // Top-right Cookie9Sided-clipped secondary photo
                Item {
                    visible: String(memWrap.mem?.insetPath ?? "").length > 0
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: 16
                    width: 64
                    height: 64

                    Image {
                        id: insetPhoto
                        anchors.fill: parent
                        source: String(memWrap.mem?.insetPath ?? "").length > 0
                            ? ("file://" + String(memWrap.mem.insetPath))
                            : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        sourceSize: Qt.size(128, 128)
                        visible: false
                    }

                    MaterialShape {
                        id: cookieMask
                        anchors.fill: parent
                        shape: MaterialShape.Shape.Cookie9Sided
                        implicitSize: 64
                        color: "#ffffff"
                        visible: false
                        layer.enabled: true
                    }

                    MaskMultiEffect {
                        anchors.fill: parent
                        source: insetPhoto
                        maskSource: cookieMask
                    }
                }

                // Bottom narrative labels
                ColumnLayout {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 20
                    spacing: 1

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("MEMORIES")
                        font.pixelSize: 10
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesCaption
                        color: Qt.rgba(1, 1, 1, 0.80)
                    }

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: String(memWrap.mem?.timeLabel ?? "")
                        font.family: FileManagerStyle.fontTitle
                        font.pixelSize: 30
                        font.italic: true
                        font.weight: Font.Light
                        color: "#ffffff"
                    }

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: String(memWrap.mem?.title ?? "")
                        font.family: FileManagerStyle.fontTitle
                        font.pixelSize: 22
                        font.variableAxes: FileManagerStyle.axesDisplay
                        color: "#ffffff"
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.topMargin: 3
                        elide: Text.ElideRight
                        text: {
                            const ph = Number(memWrap.mem?.photoCount ?? 0);
                            const vid = Number(memWrap.mem?.videoCount ?? 0);
                            return vid > 0
                                ? Translation.tr("%1 photos · %2 videos").arg(ph).arg(vid)
                                : Translation.tr("%1 photos").arg(ph);
                        }
                        font.pixelSize: 12
                        color: Qt.rgba(1, 1, 1, 0.78)
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        const dest = String(memWrap.mem?.folderPath || root.mediaData?.picturesDir || root.store.homePath);
                        root.store.navigate(dest, root.paneIndex);
                    }
                }
            }
        }
    }
}
