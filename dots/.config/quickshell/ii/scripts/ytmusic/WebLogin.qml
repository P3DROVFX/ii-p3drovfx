import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtWebEngine

ApplicationWindow {
    id: root
    required property var webProfile
    required property var session
    required property bool testMode
    visible: !testMode
    title: "II Music · Conectar YouTube Music"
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
                text: "Entre pelo site do YouTube Music. Conectar salva a sessão do player no chaveiro."
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            Button {
                text: "Conectar"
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
        onNavigationRequested: function(request) {
            if (!request.isMainFrame || root.testMode) return
            if (!/^https:\/\/(music\.youtube\.com|www\.youtube\.com|accounts\.youtube\.com|accounts\.google\.com|consent\.youtube\.com|consent\.google\.com)\//.test(request.url.toString()))
                request.reject()
        }
    }
}
