pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * Grouped surface-highest metadata rows with 18px outer / 6px inner radii
 * and cycling MaterialShape icons, matching Details.tsx:InfoRows.
 */
ColumnLayout {
    id: root

    // Array of { icon: string, label: string, value: string, condensed?: bool }
    property var rows: []

    readonly property var rowShapes: [
        MaterialShape.Shape.Cookie4Sided,
        MaterialShape.Shape.Clover4Leaf,
        MaterialShape.Shape.Sunny,
        MaterialShape.Shape.Pentagon,
        MaterialShape.Shape.Cookie6Sided,
        MaterialShape.Shape.Flower,
        MaterialShape.Shape.SoftBurst,
        MaterialShape.Shape.Cookie9Sided,
        MaterialShape.Shape.Triangle,
        MaterialShape.Shape.Clover8Leaf
    ]

    Layout.fillWidth: true
    spacing: 4

    Repeater {
        model: root.rows ?? []

        delegate: Rectangle {
            id: rowBox
            required property var modelData
            required property int index

            readonly property bool isFirst: index === 0
            readonly property bool isLast: index === ((root.rows?.length ?? 1) - 1)
            readonly property real rOuter: Math.round(18 * Appearance.rounding.scale)
            readonly property real rInner: Math.round(6 * Appearance.rounding.scale)

            Layout.fillWidth: true
            implicitHeight: Math.max(54, rowContent.implicitHeight + 16)
            color: FileManagerStyle.colSurfaceHighest
            topLeftRadius: isFirst ? rOuter : rInner
            topRightRadius: topLeftRadius
            bottomLeftRadius: isLast ? rOuter : rInner
            bottomRightRadius: bottomLeftRadius

            RowLayout {
                id: rowContent
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                anchors.topMargin: 8
                anchors.bottomMargin: 8
                spacing: 12

                MaterialShapeWrappedMaterialSymbol {
                    shape: root.rowShapes[rowBox.index % root.rowShapes.length]
                    text: String(rowBox.modelData?.icon ?? "info")
                    iconSize: 17
                    padding: 8
                    color: FileManagerStyle.colPrimaryContainer
                    colSymbol: FileManagerStyle.colOnPrimaryContainer
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: String(rowBox.modelData?.label ?? "")
                        font.pixelSize: 11
                        font.weight: Font.Bold
                        color: FileManagerStyle.colOnSurfaceVariant
                    }

                    StyledText {
                        Layout.fillWidth: true
                        elide: Text.ElideMiddle
                        text: String(rowBox.modelData?.value ?? "—")
                        font.pixelSize: 13
                        font.weight: Font.Bold
                        font.variableAxes: rowBox.modelData?.condensed ? FileManagerStyle.axesCondensed : ({})
                        color: FileManagerStyle.colOnSurface
                    }
                }
            }
        }
    }
}
