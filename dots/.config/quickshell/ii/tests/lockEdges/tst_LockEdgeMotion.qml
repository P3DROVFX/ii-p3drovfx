import QtQuick
import QtTest
import "../../modules/common" as Common
import "../../modules/common/widgets" as Widgets

TestCase {
    id: test
    name: "LockEdgeMotion"
    when: windowShown
    visible: true
    width: 640
    height: 100

    QtObject {
        id: state
        property bool screenLocked: false
        property bool workspaceRestoreInProgress: false
        property real lockEdgeProgress: 0
        property var lockEdges: []
    }

    property bool revealed: true
    Common.LockEdgeMotion {
        id: panel
        session: state
        screenName: "first"
        bottom: true
        shown: test.revealed || holdOpen
        span: 1024
        thickness: 64
        inset: 8
    }
    Common.LockEdgeMotion {
        id: islands
        session: state
        screenName: "first"
        bottom: true
        lockSide: true
        span: 692
        thickness: 48
        inset: 20
    }
    Rectangle {
        id: strip
        anchors.centerIn: parent
        width: 600
        height: 48
        layer.enabled: panel.filtering && GraphicsInfo.api !== GraphicsInfo.Software
        layer.smooth: true
        layer.mipmap: true
        layer.sourceRect: Qt.rect(-24, -24, width + 48, height + 48)
        layer.effect: Widgets.LockEdgeBlur { objectName: "edgeFilter"; motion: panel }
        Rectangle { anchors.centerIn: parent; width: 32; height: 32; radius: 16; color: "red" }
    }

    function init() {
        state.screenLocked = false;
        state.lockEdgeProgress = 0;
        state.workspaceRestoreInProgress = false;
        panel.span = 1024;
        islands.span = 692;
        panel.bottom = islands.bottom = true;
        panel.aligned = panel.available = test.revealed = true;
        islands.screenName = "first";
        compare(state.lockEdges.length, 1);
    }

    function test_handoff_data() {
        return [{ tag: "dock", bottom: true }, { tag: "bar", bottom: false }];
    }

    function test_handoff(data) {
        panel.bottom = islands.bottom = data.bottom;
        state.screenLocked = true;
        test.revealed = false; // Hover lost to the session lock.
        for (let i = 0; i <= 100; i++) {
            state.lockEdgeProgress = i / 100;
            verify(islands.morph && panel.morph);
            fuzzyCompare(panel.alpha + islands.alpha, 1, 0.0001);
            compare(panel.slide, 0);
            compare(islands.slide, 0);
            if (i === 50) {
                compare(islands.blur, 1);
                compare(panel.blur, 1);
                compare(panel.visibleWidth, islands.visibleWidth);
                verify(panel.visibleWidth < panel.span);
                verify(islands.visibleWidth < islands.span);
                const sign = data.bottom ? -1 : 1;
                fuzzyCompare(panel.inset + panel.thickness / 2 + sign * panel.shiftY,
                    islands.inset + islands.thickness / 2 + sign * islands.shiftY, 0.01);
            }
        }
        compare(islands.alpha, 1);
        compare(islands.visibleWidth, islands.span);
        compare(islands.blur, 0);
        compare(panel.alpha, 0);

        state.workspaceRestoreInProgress = true;
        state.screenLocked = false;
        for (let i = 100; i >= 0; i--) {
            state.lockEdgeProgress = i / 100;
            verify(islands.morph && panel.morph);
            fuzzyCompare(panel.alpha + islands.alpha, 1, 0.0001);
            if (i <= 24) // Wayland can release the surface from here.
                compare(panel.alpha, 1);
        }
    }

    function test_shortNotchAndLockIconNeverStretch() {
        panel.bottom = islands.bottom = false;
        panel.span = 118;
        islands.span = 48;
        state.screenLocked = true;
        for (let i = 0; i <= 100; ++i) {
            state.lockEdgeProgress = i / 100;
            compare(panel.visibleWidth, panel.span);
            compare(islands.visibleWidth, islands.span);
        }
    }

    function test_widthAndBlurKeepOneLayer() {
        state.screenLocked = true;
        panel.span = strip.width;
        let previous = panel.span;
        let filter = null;
        for (const p of [0.05, 0.20, 0.35, 0.50, 0.60]) {
            state.lockEdgeProgress = p;
            verify(panel.filtering);
            verify(panel.visibleWidth <= previous);
            previous = panel.visibleWidth;
            if (strip.GraphicsInfo.api !== GraphicsInfo.Software) {
                verify(waitForRendering(strip));
                const effect = findChild(test, "edgeFilter")?.children[0];
                verify(!!effect);
                if (filter) compare(effect, filter);
                filter = effect;
                verify(effect.status !== ShaderEffect.Error, effect.log);
                compare(effect.width, strip.width + 48);
                compare(effect.height, strip.height + 48);
            }
        }
        state.lockEdgeProgress = 1;
        verify(!panel.filtering);
    }

    function test_hiddenOnLock_mustReturnBeforeAutoHide() {
        test.revealed = false;
        state.screenLocked = true;
        state.lockEdgeProgress = 0.5;
        test.revealed = true; // Temporary empty workspace.
        verify(!islands.morph);
        verify(islands.slide > 0 && islands.slide < 1);
        compare(islands.blur, 0);
        compare(panel.alpha, 0);
        state.lockEdgeProgress = 1;
        test.revealed = false;
        state.workspaceRestoreInProgress = true;
        state.screenLocked = false;
        state.lockEdgeProgress = 0.5;
        verify(islands.morph && panel.holdOpen);
        compare(panel.blur, 1);
        state.lockEdgeProgress = 0;
        compare(panel.alpha, 1);
        verify(panel.holdOpen && panel.shown);
        state.workspaceRestoreInProgress = false;
        verify(!panel.holdOpen && !panel.shown);
    }

    function test_otherMonitorOrEdgeOrDisabled() {
        state.screenLocked = true;
        state.lockEdgeProgress = 0.5;
        islands.screenName = "second";
        verify(!islands.morph);
        islands.screenName = "first";
        panel.bottom = false;
        verify(!islands.morph);
        panel.bottom = true;
        panel.available = false;
        verify(!islands.morph);
        state.screenLocked = false;
        verify(!islands.morph);
    }

    function test_editorDoesNotForceTheDesktopOpen() {
        const preview = createTemporaryObject(previewPanel, test);
        verify(preview);
        compare(preview.alpha, 0.5);
        compare(preview.blur, 0);
        verify(!preview.holdOpen);
        compare(state.lockEdges.length, 2);
    }

    Component {
        id: previewPanel
        Common.LockEdgeMotion {
            session: state
            screenName: "second"
            bottom: false
            span: 900
            thickness: 38
            inset: 0
            progress: 0.5
            previewFade: true
        }
    }

    function test_sidePanelSlidesBothWays() {
        panel.aligned = false;
        for (const locked of [true, false]) {
            state.screenLocked = locked;
            state.lockEdgeProgress = 0.5;
            for (const edge of [panel, islands]) {
                compare(edge.blur, 0);
                compare(edge.visibleWidth, edge.span);
                verify(!edge.filtering);
                verify(edge.slide > 0 && edge.slide < 1);
            }
        }
    }
}
