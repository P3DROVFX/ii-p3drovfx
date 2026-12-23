import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * The frame every hub sub-page shares: a back button, a title, a one-line subtitle, and the
 * scrolling column the sections go in.
 *
 * The overlay that slides a sub-page in expects the page's root to carry `showBackButton` and a
 * `goBack` signal, and sets the first and listens to the second. Pages with a list of their own
 * to scroll use `HyprPickPage` instead.
 */
Item {
    id: root
    anchors.fill: parent

    signal goBack
    property bool showBackButton: false

    /// A page of this shape can push one of its own; the host is here rather than in each page
    /// that needs one, so going back from the deeper page returns here instead of two levels up.
    property alias activeSubPage: subPageOverlay.activeSubPage

    property string title: ""
    property string subtitle: ""
    property alias appIcon: header.appIcon
    property alias alert: header.alert
    /// What goes at the right end of the header.
    property alias headerActions: header.actions
    property alias flickable: page.flickable
    /// Room for the page's columns: two panes side by side need about 720.
    readonly property bool wide: root.width >= 720

    default property alias content: page.contentData

    ContentPage {
        id: page
        anchors.fill: parent
        forceWidth: false
        opacity: subPageOverlay.slideProgress

        HyprHeader {
            id: header
            visible: root.showBackButton
            title: root.title
            subtitle: root.subtitle
            onBack: root.goBack()
        }
    }

    ConfigSubPageHost {
        id: subPageOverlay
        anchors.fill: parent
        z: 10
    }
}
