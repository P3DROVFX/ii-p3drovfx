import QtQuick
import qs.iitools

/// Keeps shell topics coming while it exists and is `active` (see PhoneLink).
QtObject {
    id: root
    property list<string> topics: []
    property bool active: true
    property bool _on: false

    function _sync(): void {
        if (root.active === root._on)
            return;
        root._on = root.active;
        PhoneLink.follow(root.topics, root._on);
    }
    onActiveChanged: root._sync()
    Component.onCompleted: root._sync()
    Component.onDestruction: if (root._on) PhoneLink.follow(root.topics, false)
}
