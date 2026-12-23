import QtQuick
import QtTest
import "dock/widgets"

TestCase {
    id: testCase
    name: "DockItemSprings"
    when: windowShown
    width: 200
    height: 200
    visible: true

    Component {
        id: itemComponent
        Item {
            id: item
            width: 48
            height: 48
            property alias springs: springs
            DockItemSprings { id: springs; host: item; iconSize: 48 }
            transform: [springs.squash, springs.turn, springs.shift]
        }
    }
    function make() {
        const item = createTemporaryObject(itemComponent, testCase, { x: 60, y: 60 });
        verify(item);
        return item.springs;
    }

    // The clock stops: nothing runs on a dock nobody is touching.
    function test_restsOnTheTarget() {
        const s = make();
        compare(s.running, false);
        s.liftTarget = 4;
        verify(s.running);
        tryCompare(s, "running", false, 3000);
        compare(s.lift, 4);
        s.liftTarget = 0;
        tryCompare(s, "running", false, 3000);
        compare(s.lift, 0);
    }
    // The edge it squashes against does not move.
    function test_pressKeepsTheDockEdge() {
        const s = make();
        s.pressTarget = 1;
        tryCompare(s, "running", false, 3000);
        const edge = s.host.mapToItem(testCase, 24, 48);
        const top = s.host.mapToItem(testCase, 24, 0);
        compare(Math.round(edge.y), 108);
        verify(top.y > 62);
    }
    // It eases into place and never passes it.
    function test_arrivesWithoutBouncing() {
        const s = make();
        s.arrive(30);
        verify(s.lift < 0 && s.lift > -10);
        let highest = -99;
        const watch = () => highest = Math.max(highest, s.lift);
        s.liftChanged.connect(watch);
        tryCompare(s, "running", false, 3000);
        s.liftChanged.disconnect(watch);
        verify(highest < 0.1, "highest " + highest);
        compare(s.lift, 0);
    }
    function test_refuseComesBack() {
        const s = make();
        s.refuse();
        tryVerify(() => Math.abs(s.nudge) > 1);
        tryCompare(s, "running", false, 3000);
        compare(s.nudge, 0);
    }
    function test_leansIntoTheDrag() {
        const s = make();
        s.dragged = true;
        for (let i = 1; i < 12; i++) {
            s.dragPosition = i * 14;
            wait(16);
        }
        verify(s.lean > 1);
        s.dragged = false;
        tryCompare(s, "running", false, 3000);
        compare(s.lean, 0);
    }
}
