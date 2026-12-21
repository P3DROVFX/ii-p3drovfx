import QtQuick
import QtTest

/**
 * Pixel-centering verification test for TeButton geometry (§7.5).
 *
 * Uses a self-contained replica of TeButton's exact centering layout rule
 * (padding: 0, integer-snapped centered Row with square icon box + vertically
 * centered label) so qmltestrunner can run completely offscreen without
 * Quickshell singletons, verifying integer coordinates and <= 1 px pixel center delta.
 */
Item {
    id: root
    width: 300
    height: 120

    component TestTeButton: Rectangle {
        id: btn
        property string label: ""
        property bool hasIcon: false
        property int iconSize: 20
        property int sidePadding: label.length > 0 ? 16 : 0
        property int contentSpacing: 8
        readonly property bool hasLabel: label.length > 0
        readonly property Item contentRow: row

        implicitHeight: 44
        implicitWidth: hasLabel ? Math.round(row.implicitWidth + 2 * sidePadding) : implicitHeight
        width: implicitWidth
        height: implicitHeight
        color: "#000000"

        Item {
            anchors.fill: parent

            Row {
                id: row
                x: Math.round((parent.width - width) / 2)
                y: Math.round((parent.height - height) / 2)
                spacing: btn.hasIcon && btn.hasLabel ? btn.contentSpacing : 0

                // Solid contrast square standing in for MaterialSymbol glyph box
                Rectangle {
                    visible: btn.hasIcon
                    anchors.verticalCenter: parent.verticalCenter
                    width: btn.iconSize
                    height: btn.iconSize
                    color: "#ffffff"
                }

                // Solid contrast text label
                Text {
                    visible: btn.hasLabel
                    anchors.verticalCenter: parent.verticalCenter
                    text: btn.label
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    color: "#ffffff"
                }
            }
        }
    }

    TestTeButton {
        id: sut
        x: 20
        y: 20
    }

    TestCase {
        name: "TeButtonsCentering"
        when: windowShown

        function verifyCentered(caseName) {
            waitForRendering(sut);
            compare(sut.contentRow.x, Math.round(sut.contentRow.x), caseName + ": row.x must be integer");
            compare(sut.contentRow.y, Math.round(sut.contentRow.y), caseName + ": row.y must be integer");

            // Geometry check: row bounding box centered within <= 1 px of button center
            const rowCenterX = sut.contentRow.x + sut.contentRow.width / 2;
            const rowCenterY = sut.contentRow.y + sut.contentRow.height / 2;
            const btnCenterX = sut.width / 2;
            const btnCenterY = sut.height / 2;
            verify(Math.abs(rowCenterX - btnCenterX) <= 1.0,
                caseName + ": X center off by " + Math.abs(rowCenterX - btnCenterX));
            verify(Math.abs(rowCenterY - btnCenterY) <= 1.0,
                caseName + ": Y center off by " + Math.abs(rowCenterY - btnCenterY));

            // Pixel scan check via grabImage
            const img = grabImage(sut);
            let minX = img.width, maxX = -1, minY = img.height, maxY = -1;
            for (let y = 0; y < img.height; y++) {
                for (let x = 0; x < img.width; x++) {
                    const c = img.pixel(x, y);
                    if (c.r > 0.2 || c.g > 0.2 || c.b > 0.2) {
                        if (x < minX) minX = x;
                        if (x > maxX) maxX = x;
                        if (y < minY) minY = y;
                        if (y > maxY) maxY = y;
                    }
                }
            }
            verify(maxX >= minX && maxY >= minY, caseName + ": expected visible content pixels");
            const pixCenterX = (minX + maxX + 1) / 2;
            const pixCenterY = (minY + maxY + 1) / 2;
            verify(Math.abs(pixCenterX - btnCenterX) <= 1.5,
                caseName + ": pixel center X off by " + Math.abs(pixCenterX - btnCenterX));
            verify(Math.abs(pixCenterY - btnCenterY) <= 2.0,
                caseName + ": pixel center Y off by " + Math.abs(pixCenterY - btnCenterY));
        }

        function test_iconOnlyAllAllowedSizes() {
            const sizes = [16, 18, 20, 22, 24];
            for (let i = 0; i < sizes.length; i++) {
                sut.hasIcon = true;
                sut.label = "";
                sut.iconSize = sizes[i];
                sut.width = sut.implicitWidth;
                verifyCentered("icon-only-" + sizes[i]);
            }
        }

        function test_labelOnlyShortAndLong() {
            sut.hasIcon = false;
            sut.label = "OK";
            sut.width = sut.implicitWidth;
            verifyCentered("label-OK");

            sut.label = "Replace all";
            sut.width = sut.implicitWidth;
            verifyCentered("label-ReplaceAll");
        }

        function test_iconAndLabelAndForcedWidth() {
            sut.hasIcon = true;
            sut.iconSize = 20;
            sut.label = "Save";
            sut.width = sut.implicitWidth;
            verifyCentered("icon-and-label");

            sut.width = 200;
            verifyCentered("forced-width-200");
        }
    }
}
