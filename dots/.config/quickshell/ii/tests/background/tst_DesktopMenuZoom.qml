import QtQuick
import QtTest
import "../../modules/ii/background/wallpaper"

TestCase {
    name: "DesktopMenuZoom"

    Item {
        id: plane
        property real base: 1
        transform: [
            Scale {
                origin.x: plane.width / 2
                origin.y: plane.height / 2
                xScale: plane.base
                yScale: plane.base
            },
            Translate { id: pan },
            DesktopMenuZoom {
                id: zoom
                progress: 0
                viewportWidth: 1920
                viewportHeight: 1080
                planeWidth: plane.width * plane.base
                planeHeight: plane.height * plane.base
                left: pan.x + (plane.width - planeWidth) / 2
                top: pan.y + (plane.height - planeHeight) / 2
            }
        ]
    }

    function test_scaledPlane() {
        zoom.viewportWidth = 1920;
        zoom.viewportHeight = 1080;
        plane.width = 2000;
        plane.height = 1200;
        plane.base = 1.05;
        pan.x = 50;
        pan.y = -150;
        zoom.progress = 1;
        const a = plane.mapToItem(plane.parent, 0, 0);
        const b = plane.mapToItem(plane.parent, plane.width, plane.height);
        fuzzyCompare(a.x, -1, 0.001);
        fuzzyCompare(b.y, 1081, 0.001);
        plane.base = 1;
    }

    function test_coverage() {
        for (const size of [[1920,1080], [1080,1920], [3440,1440], [1537,865]]) {
            zoom.viewportWidth = size[0];
            zoom.viewportHeight = size[1];
            for (const ratio of [1, 1.01, 1.07, 1.3]) {
                plane.width = size[0] * ratio;
                plane.height = size[1] * ratio;
                for (const offset of [0, 0.1, 0.5, 0.9, 1]) {
                    pan.x = (size[0] - plane.width) * offset;
                    pan.y = (size[1] - plane.height) * (1 - offset);
                    for (const t of [0, 0.25, 0.75, 1, 0.5, 0]) {
                        zoom.progress = t;
                        const a = plane.mapToItem(plane.parent, 0, 0);
                        const b = plane.mapToItem(plane.parent, plane.width, plane.height);
                        verify(a.x <= 0.001 && a.y <= 0.001);
                        verify(b.x >= size[0] - 0.001 && b.y >= size[1] - 0.001);
                        if (ratio === 1 || t === 0)
                            compare(zoom.xScale, 1);
                        if (ratio >= 1.07)
                            fuzzyCompare(zoom.xScale, 1 - 0.025 * t, 0.00001);
                    }
                }
            }
        }
    }
}
