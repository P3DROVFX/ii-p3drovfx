import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine

ApplicationWindow {
    id: root
    required property var webProfile
    required property var session
    required property bool testMode
    required property var texts
    visible: !testMode
    title: texts.title
    width: 860
    height: 740
    minimumWidth: 520
    minimumHeight: 480

    header: ToolBar {
        RowLayout {
            anchors.fill: parent
            anchors.margins: 8
            Label {
                id: message
                text: root.texts.intro
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            Button {
                text: root.texts.connect
                enabled: browser.url.toString().startsWith("https://music.youtube.com/") && !browser.loading
                onClicked: root.session.save(browser.url)
            }
        }
        implicitHeight: 76
    }
    Connections {
        target: root.session
        function onResult(text) { message.text = text }
    }
    WebEngineView {
        id: browser
        anchors.fill: parent
        profile: root.webProfile
        url: root.testMode ? "about:blank" : "https://music.youtube.com/"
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
            message.text = root.texts.blocked.replace("%1", host)
            console.warn("sign-in: blocked", host)
        }
    }
}
