pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * A live notification on the phone: an order on its way, a ride arriving. What is happening
 * and when it is here, and the app itself travelling the road there. One without progress
 * has no road: the app stands beside the words, as on any other card.
 */
Item {
    id: root
    anchors.fill: parent

    /** Example data from the Settings preview (IslandPreviewStage); null on the island. */
    property var sample: null
    readonly property var lives: Array.from((root.sample ? root.sample.lives : KdeConnectService.shownLives) ?? [])
    property string chosen: ""
    readonly property var current: root.sample
        ? (root.lives.find(live => live.id === root.chosen) ?? root.lives[0] ?? null)
        : (KdeConnectService.activeLive ?? root.lives[0] ?? null)
    /** Kept through the fold, when the phone's has already ended. */
    property var live: null
    onCurrentChanged: if (root.current) root.live = root.current
    readonly property var view: root.live ? KdeConnectService.liveView(root.live) : null
    readonly property var match: root.view?.match ?? null
    readonly property bool isSportsCard: root.match !== null
        && (String(root.match.homeLogo ?? "") !== "" || String(root.match.awayLogo ?? "") !== "")
    readonly property bool matchHasScore: root.match !== null
        && String(root.match.homeScore ?? "") !== ""
        && String(root.match.awayScore ?? "") !== ""
    readonly property var others: root.lives.filter(live => live.id !== root.live?.id).slice(0, 2)

    readonly property bool routed: !root.isSportsCard && ((root.view?.progress ?? -1) >= 0 || (root.view?.indeterminate ?? false))
    readonly property string clock: KdeConnectService.liveClock(root.live, ticker.now)
    /** Not twice: "Arriving in 4 min" already says it. */
    readonly property bool said: (root.view?.chipValue ?? "") !== "" && (root.view?.status ?? "").includes(root.view.chipValue)
    readonly property string value: root.said ? "" : root.view?.chipValue || root.clock
    /** The line under it all: what the value is, else whatever more the app says. */
    readonly property string detail: root.view?.chipValue && root.view.chipLabel ? root.view.chipLabel : root.view?.detail ?? ""
    readonly property var heroItems: root.isSportsCard ? [homeCrestPlate, sportsScoreText, awayCrestPlate] : [traveller]

    readonly property real margin: 22
    readonly property real inner: root.preferredExpandedWidth - 2 * root.margin
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    readonly property real roadY: root.margin + words.implicitHeight + 14
    readonly property real footY: root.isSportsCard ? root.margin + sportsCard.implicitHeight + 16
        : root.routed ? root.roadY + road.height + 16
        : root.margin + Math.max(words.implicitHeight, traveller.size) + 16
    readonly property real chipsY: root.footY + 52 + 12
    readonly property real preferredExpandedHeight: root.others.length > 0 ? root.chipsY + 36 + root.margin
        : root.footY + 52 + root.margin
    implicitHeight: root.preferredExpandedHeight

    Timer {
        id: ticker
        property double now: Date.now()
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: root.visible && (root.live?.chrono ?? 0) > 0
        onTriggered: ticker.now = Date.now()
    }

    // ── Sports matchup layout (when club crests are present) ─────────────────
    Column {
        id: sportsCard
        visible: root.isSportsCard
        x: root.margin
        y: root.margin
        width: root.inner
        spacing: 10

        CardTitle {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: [root.view?.appName, root.match?.league].filter(s => s).join(" · ")
        }

        Item {
            width: parent.width
            height: 98

            Column {
                x: 0
                width: 104
                spacing: 6
                MaterialShape {
                    id: homeCrestPlate
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitSize: 68
                    shape: MaterialShape.Shape.Cookie9Sided
                    color: Appearance.colors.colSecondaryContainer
                    Image {
                        anchors.centerIn: parent
                        width: 44
                        height: 44
                        source: String(root.match?.homeLogo ?? "")
                        sourceSize: Qt.size(96, 96)
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        smooth: true
                        mipmap: true
                    }
                }
                StyledText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: String(root.match?.home ?? "")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 700 })
                    color: Appearance.colors.colOnLayer0
                }
            }

            Column {
                anchors.centerIn: parent
                width: parent.width - 216
                spacing: 2
                StyledText {
                    id: sportsScoreText
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: root.matchHasScore
                        ? `${root.match.homeScore}–${root.match.awayScore}`
                        : String(root.match?.kickoff || root.value || "")
                    textFormat: Text.PlainText
                    maximumLineCount: 1
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 22
                    font.family: Appearance.font.family.title
                    font.pixelSize: root.matchHasScore ? 44 : 34
                    font.variableAxes: ({ "wght": 780, "wdth": 106, "ROND": 100 })
                    font.features: ({ "tnum": 1 })
                    color: root.matchHasScore ? Appearance.colors.colOnLayer0 : Appearance.colors.colPrimary
                }
                StyledText {
                    width: parent.width
                    visible: text !== ""
                    horizontalAlignment: Text.AlignHCenter
                    text: String(root.match?.status ?? "")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 620 })
                    color: Appearance.colors.colSubtext
                }
            }

            Column {
                anchors.right: parent.right
                width: 104
                spacing: 6
                MaterialShape {
                    id: awayCrestPlate
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitSize: 68
                    shape: MaterialShape.Shape.Cookie9Sided
                    color: Appearance.colors.colSecondaryContainer
                    Image {
                        anchors.centerIn: parent
                        width: 44
                        height: 44
                        source: String(root.match?.awayLogo ?? "")
                        sourceSize: Qt.size(96, 96)
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        smooth: true
                        mipmap: true
                    }
                }
                StyledText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: String(root.match?.away ?? "")
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 700 })
                    color: Appearance.colors.colOnLayer0
                }
            }
        }

        StyledText {
            width: parent.width
            visible: text !== ""
            horizontalAlignment: Text.AlignHCenter
            text: String(root.match?.summary ?? "")
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colSubtext
        }
    }

    // ── Generic live notification layout ─────────────────────────────────────
    Column {
        id: words
        visible: !root.isSportsCard
        x: root.routed ? root.margin : root.margin + traveller.size + 18
        y: root.margin + (root.routed ? 0 : Math.max(0, (traveller.size - words.implicitHeight) / 2))
        width: root.margin + root.inner - x
        spacing: 0
        CardTitle {
            width: parent.width
            text: root.view?.appName ?? ""
        }
        StyledText {
            width: parent.width
            text: root.view?.status ?? ""
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            font.family: Appearance.font.family.title
            font.pixelSize: 24
            font.variableAxes: ({ "wght": 740, "wdth": 104, "ROND": 100 })
            color: Appearance.colors.colOnLayer0
        }
        StyledText {
            width: parent.width
            visible: text !== ""
            text: root.value
            textFormat: Text.PlainText
            maximumLineCount: 1
            elide: Text.ElideRight
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 22
            font.family: Appearance.font.family.title
            font.pixelSize: 40
            font.variableAxes: ({ "wght": 760, "wdth": 108, "ROND": 100 })
            font.features: ({ "tnum": 1 })
            color: Appearance.colors.colPrimary
        }
        StyledText {
            width: parent.width
            visible: text !== ""
            text: root.detail
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.normal
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 560 })
            color: Appearance.colors.colSubtext
        }
    }

    JourneyTrack {
        id: road
        visible: root.routed
        x: root.margin
        y: root.roadY
        width: root.inner
        height: travellerSize
        value: Math.max(0, root.view?.progress ?? 0)
        indeterminate: root.view?.indeterminate ?? false
    }
    PhotoPortrait {
        id: traveller
        visible: !root.isSportsCard
        x: root.routed ? road.x + road.travellerX - width / 2 : root.margin
        y: root.routed ? road.y : root.margin
        size: root.routed ? road.travellerSize : 88
        picture: root.view?.iconPath ?? ""
        symbol: "electric_moped"
        shape: road.arrived && root.routed ? MaterialShape.Shape.Circle : MaterialShape.Shape.Cookie9Sided
        fill: road.arrived && root.routed ? Appearance.m3colors.m3success : Appearance.colors.colPrimary
        ink: road.arrived && root.routed ? Appearance.m3colors.m3onSuccess : Appearance.colors.colOnPrimary
    }

    IconAction {
        id: away
        x: root.margin
        y: root.footY
        materialIcon: "visibility_off"
        hint: Translation.tr("Hide until it changes")
        onClicked: if (root.live) KdeConnectService.putLiveAway(root.live)
    }
    NeuralButton {
        x: away.x + away.width + 8
        y: root.footY
        width: root.margin + root.inner - x
        height: 52
        minimumWidth: 0
        tone: NeuralButton.Tone.Primary
        materialIcon: "open_in_new"
        iconSize: 22
        mainText: Translation.tr("Open on phone")
        textSize: Appearance.font.pixelSize.large
        onClicked: if (root.live) KdeConnectService.openNotificationIntent(root.live.publicId)
    }

    Item {
        visible: root.others.length > 0
        x: root.margin
        y: root.chipsY
        width: root.inner
        height: 36
        clip: true
        Row {
            spacing: 6
            Repeater {
                // By position: the list is a new one with every change on the phone.
                model: root.others.length
                delegate: TrayChip {
                    id: chip
                    required property int index
                    readonly property var other: root.others[chip.index] ?? null
                    readonly property var otherView: chip.other ? KdeConnectService.liveView(chip.other) : null
                    readonly property bool sameApp: (chip.otherView?.appName ?? "") !== "" && root.lives.filter(l => l.appName === chip.otherView.appName).length > 1
                    readonly property string chipHead: chip.sameApp ? (chip.otherView?.status || chip.otherView?.appName || "") : (chip.otherView?.appName ?? "")
                    label: [chip.chipHead, chip.otherView?.chipValue].filter(part => part).join(" · ")
                    counting: true
                    onClicked: {
                        if (root.sample)
                            root.chosen = chip.other.id;
                        else
                            KdeConnectService.selectLive(chip.other.id);
                    }
                    StyledToolTip {
                        text: chip.otherView?.status ?? ""
                    }
                }
            }
        }
    }
}
