import QtQuick

Loader {
    id: root

    required property int pageIndex
    required property int currentPage
    required property int previousPage
    required property bool transitioning
    required property bool prefetch
    required property bool editing

    readonly property int distance: Math.abs(pageIndex - currentPage)

    // Keep both sides of a swipe alive and preserve mouse grabs across pages in edit mode.
    active: editing || distance === 0
        || (distance === 1 && (prefetch || transitioning))
        || (transitioning && pageIndex === previousPage)

    // Arm incubation before prefetch activates the loader, even while the sidebar is closed.
    // Selecting a still-incubating page completes it immediately. Never show a partial grid.
    asynchronous: !editing && distance > 0 && (prefetch || !transitioning)
    visible: status === Loader.Ready
}
