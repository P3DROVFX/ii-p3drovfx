import QtQuick
import qs.services
import qs.music

// MusicQueryView (§10.5) for page headers: skeleton while loading, then the
// empty / error / expired state. Ready content is the page's own delegates.
Item {
    id: root
    property MusicQuery query: null
    property string skeleton: "rows"     // rows | cards
    property int skeletonCount: 8
    property string emptyTitle: Translation.tr("Nothing here yet")
    property string emptyText: ""
    property string emptySymbol: ""
    property string emptyAction: ""
    property bool signInRequired: false
    signal emptyActivated()

    readonly property string mode: signInRequired && !MusicStore.signedIn ? "signin"
        : !query ? "" : query.status === "loading" ? "loading"
        : ["error", "expired", "empty"].includes(query.status) ? query.status : ""
    visible: mode.length > 0
    implicitHeight: mode === "loading" ? skel.implicitHeight + MusicStyle.gapLarge
        : mode ? empty.implicitHeight + MusicStyle.emptyMargin * 2 : 0

    MusicSkeleton {
        id: skel
        width: parent.width
        visible: root.mode === "loading"
        shown: visible
        variant: root.skeleton
        count: root.skeletonCount
    }
    MusicEmptyState {
        id: empty
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(parent.width, MusicStyle.emptyMaxWidth)
        visible: root.mode && root.mode !== "loading"
        kind: root.mode === "empty" ? "empty" : root.mode
        title: root.mode === "empty" ? root.emptyTitle
            : root.mode === "signin" ? Translation.tr("Sign in to see your library")
            : root.mode === "error" ? Translation.tr("Could not load")
            : Translation.tr("Your session expired")
        text: root.mode === "empty" ? root.emptyText
            : root.mode === "error" ? Translation.tr("Check your connection and try again.")
            : root.mode === "expired" ? Translation.tr("Sign in again to keep listening with your account.") : ""
        symbol: root.mode === "empty" ? root.emptySymbol : ""
        actionLabel: root.mode === "empty" ? root.emptyAction
            : root.mode === "error" ? Translation.tr("Try again")
            : root.mode === "expired" ? Translation.tr("Reconnect") : Translation.tr("Sign in")
        onAction: {
            if (root.mode === "empty") root.emptyActivated();
            else if (root.mode === "error") root.query.load(true);
            else MusicStore.signIn();
        }
    }
}
