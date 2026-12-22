import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Paged list footer (§7.3): loading | error | expired | end | none.
// When the list can load more and the footer scrolls into view, it asks for the next page.
Item {
    id: root
    property MusicQuery query: null
    property string state: query?.footer ?? "none"
    property string endText: Translation.tr("You reached the end of the list")
    property string errorText: Translation.tr("Could not load more")
    signal retry()
    signal reload()

    implicitHeight: state === "none" ? (query?.hasMore ? MusicStyle.statusRowHeight : 0)
        : state === "end" ? note.implicitHeight : MusicStyle.statusRowHeight + MusicStyle.gap

    RowLayout {
        anchors.centerIn: parent
        visible: root.state === "loading"
        spacing: MusicStyle.gap
        MaterialLoadingIndicator {
            loading: root.state === "loading"
            implicitSize: MusicStyle.listFooterSpinner
            color: "transparent"
            shapeColor: MusicStyle.colPrimary
        }
        MusicText {
            text: Translation.tr("Loading more")
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textBodySize
        }
    }
    MusicStatusRow {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        visible: root.state === "error" || root.state === "expired"
        symbol: root.state === "error" ? "error" : "sync_problem"
        text: root.state === "error" ? root.errorText : Translation.tr("The list changed")
        actionLabel: root.state === "error" ? Translation.tr("Try again") : Translation.tr("Reload")
        onRetry: {
            if (root.state === "error") {
                root.retry();
                root.query?.more();
            } else {
                root.reload();
                root.query?.load(true);
            }
        }
    }
    MusicEndNote {
        id: note
        anchors.left: parent.left
        anchors.right: parent.right
        visible: root.state === "end"
        text: root.endText
    }
}
