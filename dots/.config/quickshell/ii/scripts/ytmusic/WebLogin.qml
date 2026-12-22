import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtWebEngine

ApplicationWindow {
    id: root
    required property var webProfile
    required property var session
    required property bool testMode
    required property var texts
    required property var colors
    readonly property string address: browser.url.toString()
    readonly property string host: address.replace(/^[a-z]+:\/*/i, "").split(/[\/?#]/)[0]
    readonly property bool secure: address.startsWith("https://")
    property string notice: ""
    readonly property bool canConnect: address.startsWith("https://music.youtube.com/") && !browser.loading
    visible: !testMode
    title: texts.title
    width: 860
    height: 780
    minimumWidth: 520
    minimumHeight: 480
    color: colors.surface

    header: Rectangle {
        color: root.colors.surface
        implicitHeight: bar.implicitHeight + 24
        ColumnLayout {
            id: bar
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            spacing: 10
            RowLayout {
                spacing: 10
                // Whose page this is, as any browser shows it.
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 40
                    radius: height / 2
                    color: root.colors.field
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        spacing: 10
                        Item {
                            visible: root.secure
                            implicitWidth: 12
                            implicitHeight: 16
                            Rectangle {
                                x: 2
                                width: 8
                                height: 11
                                radius: 4
                                color: "transparent"
                                border.width: 2
                                border.color: root.colors.primary
                            }
                            Rectangle {
                                y: 6
                                width: 12
                                height: 9
                                radius: 2
                                color: root.colors.primary
                            }
                        }
                        Label {
                            Layout.fillWidth: true
                            text: root.host
                            textFormat: Text.PlainText
                            elide: Text.ElideLeft
                            color: root.colors.text
                            font.pixelSize: 15
                            font.weight: Font.Medium
                        }
                    }
                }
                Button {
                    id: connect
                    enabled: root.canConnect
                    implicitHeight: 40
                    leftPadding: 24
                    rightPadding: 24
                    onClicked: {
                        root.notice = "";
                        root.session.save(browser.url);
                    }
                    contentItem: Label {
                        text: root.texts.connect
                        color: connect.enabled ? root.colors.onPrimary : root.colors.subtext
                        font.pixelSize: 15
                        font.weight: Font.DemiBold
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        radius: height / 2
                        color: connect.enabled ? root.colors.primary : root.colors.field
                        opacity: connect.down ? 0.8 : 1
                    }
                }
            }
            Label {
                Layout.fillWidth: true
                text: root.notice || (root.canConnect ? root.texts.ready : root.texts.intro)
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: root.colors.subtext
                font.pixelSize: 13
            }
        }
    }
    Connections {
        target: root.session
        function onResult(text) { root.notice = text }
    }
    WebEngineView {
        id: browser
        anchors.fill: parent
        profile: root.webProfile
        url: root.testMode ? "about:blank" : "https://music.youtube.com/"
        onUrlChanged: root.notice = ""
        // Only Google's own pages. After the password and the second step it goes through more than
        // accounts.google.com: the account pages of the country (accounts.google.com.br), which set
        // its cookies, and notices on other subdomains (gds, myaccount).
        readonly property var allowed: /^https:\/\/(([a-z0-9-]+\.)*(google|youtube)\.com|accounts\.google\.((com|co)\.)?[a-z]{2})(:443)?\//i
        onNavigationRequested: function(request) {
            const url = request.url.toString()
            if (!request.isMainFrame || root.testMode || allowed.test(url)) return
            request.reject()
            // Never in silence: the page would look as if it were loading forever.
            const host = url.replace(/^[a-z]+:\/*/i, "").split(/[\/?#]/)[0]
            root.notice = root.texts.blocked.replace("%1", host)
            console.warn("sign-in: blocked", host)
        }
    }
}
