import QtQuick
import QtTest
import "../../modules/common/quickToggles/androidStyle" as Style

TestCase {
    name: "QuickTogglePageLoader"

    Component {
        id: page
        Style.QuickTogglePageLoader {
            pageIndex: 1
            currentPage: 0
            previousPage: 0
            prefetch: false
            transitioning: false
            editing: false
            sourceComponent: Item {}
        }
    }

    function test_neighbor_reused_and_released_on_close() {
        const loader = createTemporaryObject(page, this)
        compare(loader.status, Loader.Null)
        loader.prefetch = true
        verify(loader.asynchronous)
        compare(loader.status, Loader.Loading)
        tryCompare(loader, "status", Loader.Ready)
        const tileGrid = loader.item
        loader.currentPage = 1
        verify(!loader.asynchronous)
        compare(loader.item, tileGrid)
        loader.currentPage = 2
        compare(loader.item, tileGrid)
        loader.prefetch = false
        compare(loader.status, Loader.Null)
    }

    function test_fast_navigation_and_edit() {
        const loader = createTemporaryObject(page, this, { prefetch: true })
        loader.currentPage = 1
        compare(loader.status, Loader.Ready)
        loader.previousPage = 1
        loader.transitioning = true
        loader.currentPage = 3
        compare(loader.status, Loader.Ready)
        loader.transitioning = false
        compare(loader.status, Loader.Null)
        loader.editing = true
        compare(loader.status, Loader.Ready)
        loader.editing = false
        compare(loader.status, Loader.Null)
    }

    function test_swipe_without_prefetch() {
        const loader = createTemporaryObject(page, this)
        loader.transitioning = true
        compare(loader.status, Loader.Ready)
        loader.currentPage = 1
        loader.transitioning = false
        compare(loader.status, Loader.Ready)
    }
}
