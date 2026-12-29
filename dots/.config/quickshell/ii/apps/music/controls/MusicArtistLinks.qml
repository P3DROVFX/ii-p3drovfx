pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.music

// Reusable inline artist (and optional album) link list with elision, hover,
// keyboard focus, and single-click navigation that yields to Flickable drag
// scroll while blocking parent row/bar activation.
Item {
    id: root

    property var artists: []
    property string prefixText: ""
    property string suffixText: ""
    property bool suffixTabular: false
    property string albumName: ""
    property string albumId: ""
    property string fallbackText: ""
    property string separator: ", "
    property string partSeparator: " · "
    property color color: MusicStyle.colSubtext
    property color hoverColor: MusicStyle.colPrimary
    property color pressedColor: root.hoverColor
    property real baseOpacity: 1.0
    property real hoverOpacity: 1.0
    property real pressedOpacity: Math.min(root.hoverOpacity, 0.78)
    property int pixelSize: MusicStyle.textSmallSize
    property int weight: MusicStyle.textSmallWeight
    property int lineHeightMode: Text.FixedHeight
    property real lineHeight: MusicStyle.textSmallLineHeight
    property bool wrap: false

    signal navigated()

    readonly property var normalizedArtists: {
        const list = Array.isArray(root.artists) ? root.artists : [];
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const entry = list[i];
            if (typeof entry === "string") {
                const name = entry.trim();
                if (name) out.push({ name: name, id: "" });
            } else if (entry) {
                const name = String(entry.name || "").trim();
                const id = String(entry.id || "").trim();
                if (name) out.push({ name: name, id: id });
            }
        }
        return out;
    }
    readonly property string cleanAlbum: (root.albumName || "").trim()
    readonly property bool hasLinks: root.normalizedArtists.length > 0 || root.cleanAlbum.length > 0
    // Links are dear to make, and every player bar and dock has them, on screen or not. Making them
    // all again took most of the time of a song change. So they are made for a number of names, and
    // take the names from here: the same ones in another array change nothing, other ones change the
    // text, and what is out of sight waits until it is seen.
    property var tokens: []
    readonly property string _tokenText: JSON.stringify(root._makeTokens())
    property string _taken: "[]"
    function _take(): void {
        if (!root.visible || root._taken === root._tokenText) return;
        root._taken = root._tokenText;
        root.tokens = JSON.parse(root._taken);
    }
    on_TokenTextChanged: root._take()
    onVisibleChanged: root._take()
    Component.onCompleted: root._take()
    readonly property var _none: ({ kind: "text", text: "", id: "", tabular: false })
    function _makeTokens(): var {
        if (!root.hasLinks) return [];
        const out = [];
        if (root.prefixText.length > 0)
            out.push({ kind: "text", text: root.prefixText, id: "", tabular: false });
        for (let i = 0; i < root.normalizedArtists.length; i++) {
            if (i > 0)
                out.push({ kind: "text", text: root.separator, id: "", tabular: false });
            out.push({
                kind: "artist",
                text: root.normalizedArtists[i].name,
                id: root.normalizedArtists[i].id,
                tabular: false
            });
        }
        if (root.cleanAlbum.length > 0) {
            if (root.normalizedArtists.length > 0)
                out.push({ kind: "text", text: root.partSeparator, id: "", tabular: false });
            out.push({
                kind: "album",
                text: root.cleanAlbum,
                id: (root.albumId || "").trim(),
                tabular: false
            });
        }
        if (root.suffixText.length > 0)
            out.push({ kind: "text", text: root.suffixText, id: "", tabular: root.suffixTabular });
        return out;
    }

    implicitWidth: root.hasLinks
        ? (root.wrap ? flowLine.implicitWidth : singleLine.totalImplicitWidth)
        : fallbackLabel.implicitWidth
    implicitHeight: root.hasLinks
        ? (root.wrap ? flowLine.implicitHeight : singleLine.implicitHeight)
        : (root.fallbackText.length > 0 ? fallbackLabel.implicitHeight : 0)

    function activateToken(token) {
        if (!token || token.kind === "text") return;
        root.navigated();
        if (token.kind === "album")
            MusicNav.openAlbum(token.text, token.id);
        else
            MusicNav.openArtist(token.text, token.id);
    }

    // Single-line mode with exact right-edge elision.
    Item {
        id: singleLine
        visible: root.hasLinks && !root.wrap
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        implicitHeight: {
            let h = 0;
            for (let i = 0; i < lineRepeater.count; i++) {
                const it = lineRepeater.itemAt(i);
                if (it && it.implicitHeight > h) h = it.implicitHeight;
            }
            return h > 0 ? h : root.lineHeight;
        }
        readonly property real totalImplicitWidth: {
            let sum = 0;
            for (let i = 0; i < lineRepeater.count; i++) {
                const it = lineRepeater.itemAt(i);
                if (it) sum += it.naturalWidth;
            }
            return sum;
        }
        clip: true

        function offsetFor(idx) {
            let sum = 0;
            for (let i = 0; i < idx; i++) {
                const it = lineRepeater.itemAt(i);
                if (it) sum += it.width;
            }
            return sum;
        }

        Repeater {
            id: lineRepeater
            model: root.hasLinks && !root.wrap ? root.tokens.length : 0

            Item {
                id: tokenItem
                required property int index
                readonly property var modelData: root.tokens[index] ?? root._none
                readonly property bool interactive: modelData.kind !== "text"
                readonly property real startX: singleLine.offsetFor(index)
                readonly property real naturalWidth: interactive ? linkBtn.implicitWidth : plainText.implicitWidth
                readonly property real availableWidth: singleLine.width > 0
                    ? Math.max(0, singleLine.width - startX)
                    : naturalWidth

                x: startX
                y: 0
                width: Math.min(naturalWidth, availableWidth)
                height: singleLine.height
                implicitHeight: interactive ? linkBtn.implicitHeight : plainText.implicitHeight
                visible: singleLine.width <= 0 || availableWidth > 0

                MusicText {
                    id: plainText
                    visible: !tokenItem.interactive
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: tokenItem.modelData.text
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: root.color
                    opacity: root.baseOpacity
                    font.pixelSize: root.pixelSize
                    font.weight: root.weight
                    font.features: tokenItem.modelData.tabular ? MusicStyle.tabular : ({})
                    lineHeightMode: root.lineHeightMode
                    lineHeight: root.lineHeight
                }

                AbstractButton {
                    id: linkBtn
                    visible: tokenItem.interactive
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    padding: 0
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    activeFocusOnTab: tokenItem.visible && tokenItem.interactive
                    implicitWidth: linkLabel.implicitWidth
                    implicitHeight: linkLabel.implicitHeight
                    Accessible.role: Accessible.Link
                    Accessible.name: tokenItem.modelData.text
                    onClicked: root.activateToken(tokenItem.modelData)

                    HoverHandler {
                        enabled: linkBtn.visible
                        cursorShape: Qt.PointingHandCursor
                    }

                    background: MusicFocusRing {
                        active: linkBtn.visualFocus
                        radiusValue: MusicStyle.radiusTiny
                    }

                    contentItem: MusicText {
                        id: linkLabel
                        readonly property bool linkActive: linkBtn.hovered || linkBtn.visualFocus || linkBtn.down
                        text: tokenItem.modelData.text
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: linkBtn.down ? root.pressedColor : (linkActive ? root.hoverColor : root.color)
                        opacity: linkBtn.down ? root.pressedOpacity : (linkActive ? root.hoverOpacity : root.baseOpacity)
                        font.pixelSize: root.pixelSize
                        font.weight: root.weight
                        lineHeightMode: root.lineHeightMode
                        lineHeight: root.lineHeight

                        Behavior on color {
                            enabled: MusicStyle.animate
                            ColorAnimation {
                                duration: MusicStyle.motionFast.duration
                                easing.type: MusicStyle.motionFast.type
                                easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                            }
                        }
                        Behavior on opacity {
                            enabled: MusicStyle.animate
                            NumberAnimation {
                                duration: MusicStyle.motionFast.duration
                                easing.type: MusicStyle.motionFast.type
                                easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                            }
                        }

                        MusicLinkUnderline {
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            active: linkLabel.linkActive
                            color: linkBtn.down ? root.pressedColor : root.hoverColor
                            activeOpacity: linkBtn.down ? root.pressedOpacity : root.hoverOpacity
                        }
                    }
                }
            }
        }
    }

    // Wrapped multi-line mode (used by MusicHero).
    Flow {
        id: flowLine
        visible: root.hasLinks && root.wrap
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0

        Repeater {
            model: root.hasLinks && root.wrap ? root.tokens.length : 0

            Item {
                id: wrapToken
                required property int index
                readonly property var modelData: root.tokens[index] ?? root._none
                readonly property bool interactive: modelData.kind !== "text"
                readonly property real naturalWidth: interactive ? wrapLinkBtn.implicitWidth : wrapPlainText.implicitWidth

                width: flowLine.width > 0 ? Math.min(naturalWidth, flowLine.width) : naturalWidth
                implicitHeight: interactive ? wrapLinkBtn.implicitHeight : wrapPlainText.implicitHeight
                height: implicitHeight

                MusicText {
                    id: wrapPlainText
                    visible: !wrapToken.interactive
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: wrapToken.modelData.text
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: root.color
                    opacity: root.baseOpacity
                    font.pixelSize: root.pixelSize
                    font.weight: root.weight
                    font.features: wrapToken.modelData.tabular ? MusicStyle.tabular : ({})
                    lineHeightMode: root.lineHeightMode
                    lineHeight: root.lineHeight
                }

                AbstractButton {
                    id: wrapLinkBtn
                    visible: wrapToken.interactive
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    padding: 0
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    activeFocusOnTab: wrapLinkBtn.visible
                    implicitWidth: wrapLinkLabel.implicitWidth
                    implicitHeight: wrapLinkLabel.implicitHeight
                    Accessible.role: Accessible.Link
                    Accessible.name: wrapToken.modelData.text
                    onClicked: root.activateToken(wrapToken.modelData)

                    HoverHandler {
                        enabled: wrapLinkBtn.visible
                        cursorShape: Qt.PointingHandCursor
                    }

                    background: MusicFocusRing {
                        active: wrapLinkBtn.visualFocus
                        radiusValue: MusicStyle.radiusTiny
                    }

                    contentItem: MusicText {
                        id: wrapLinkLabel
                        readonly property bool linkActive: wrapLinkBtn.hovered || wrapLinkBtn.visualFocus || wrapLinkBtn.down
                        text: wrapToken.modelData.text
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: wrapLinkBtn.down ? root.pressedColor : (linkActive ? root.hoverColor : root.color)
                        opacity: wrapLinkBtn.down ? root.pressedOpacity : (linkActive ? root.hoverOpacity : root.baseOpacity)
                        font.pixelSize: root.pixelSize
                        font.weight: root.weight
                        lineHeightMode: root.lineHeightMode
                        lineHeight: root.lineHeight

                        Behavior on color {
                            enabled: MusicStyle.animate
                            ColorAnimation {
                                duration: MusicStyle.motionFast.duration
                                easing.type: MusicStyle.motionFast.type
                                easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                            }
                        }
                        Behavior on opacity {
                            enabled: MusicStyle.animate
                            NumberAnimation {
                                duration: MusicStyle.motionFast.duration
                                easing.type: MusicStyle.motionFast.type
                                easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                            }
                        }

                        MusicLinkUnderline {
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            active: wrapLinkLabel.linkActive
                            color: wrapLinkBtn.down ? root.pressedColor : root.hoverColor
                            activeOpacity: wrapLinkBtn.down ? root.pressedOpacity : root.hoverOpacity
                        }
                    }
                }
            }
        }
    }

    MusicText {
        id: fallbackLabel
        visible: !root.hasLinks && root.fallbackText.length > 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: root.fallbackText
        textFormat: Text.PlainText
        wrapMode: root.wrap ? Text.Wrap : Text.NoWrap
        elide: Text.ElideRight
        color: root.color
        opacity: root.baseOpacity
        font.pixelSize: root.pixelSize
        font.weight: root.weight
        lineHeightMode: root.lineHeightMode
        lineHeight: root.lineHeight
    }
}
