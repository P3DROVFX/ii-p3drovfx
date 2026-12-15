pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.apps.filemanager.views as Files

/**
 * A desktop folder as the folder art draws it (desktopIcons.folderArt):
 * a Material shape wearing the folder's symbol, or the file manager's
 * folder. It fills its box. The tile, the folder's menu and its Details
 * page all draw this one, so a folder looks the same wherever it shows.
 */
Item {
    id: root

    required property var entry
    // The colour family of the card the folder sits on: { accent, onAccent, onCard }.
    required property var family
    // Hover, and hover or selection: the tile's own states.
    property bool pointed: false
    property bool lit: false
    readonly property string art: Config.options.background.desktopIcons.folderArt ?? "fileManager"
    readonly property bool previews: Config.options.background.desktopIcons.folderPreviews ?? false
    readonly property bool outline: Config.options.background.desktopIcons.outlineFolderSymbols ?? false

    Loader {
        anchors.fill: parent
        sourceComponent: root.art === "shapes" ? shapeArt : fileManagerArt
    }

    // The shape in its family's accent. Hover morphs it to the rounded
    // square (shape = state), steps its fill toward the on-accent and lifts
    // it to 1.02. With outlined symbols, hover and selection fill the symbol,
    // and give it weight and grade on the same frame, so a symbol drawn in
    // lines only (code, tune, usb), which has no filled form, still answers.
    Component {
        id: shapeArt
        Item {
            scale: root.pointed ? 1.02 : 1
            Behavior on scale {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
            MaterialShape {
                anchors.fill: parent
                shapeString: root.pointed ? "Square" : DesktopShortcuts.folderShapeOf(root.entry)
                color: root.pointed ? ColorUtils.mix(root.family.accent, root.family.onAccent, 0.9) : root.family.accent
                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }
            }
            MaterialSymbol {
                id: folderSymbol
                anchors.centerIn: parent
                text: DesktopShortcuts.folderSymbolOf(root.entry)
                iconSize: Math.round(parent.width * 0.47)
                fill: !root.outline || root.lit ? 1 : 0
                weight: root.outline ? (folderSymbol.truncatedFill ? 700 : 500) : 400
                grade: root.outline && folderSymbol.truncatedFill ? 200 : 0
                color: root.family.onAccent
            }
        }
    }

    // The file manager's folder in its family's accent: papers for what it
    // holds (its pictures on them when previews are on), which rise on hover
    // and selection.
    Component {
        id: fileManagerArt
        Item {
            Files.FolderArt {
                anchors.centerIn: parent
                width: Math.round(parent.width * 1.15)
                height: Math.round(width / 1.25)
                item: ({
                    "previews": root.previews ? (DesktopShortcuts.folderPreviews[root.entry.path] ?? []) : [],
                    "childCount": DesktopShortcuts.folderChildren[root.entry.path] ?? 0
                })
                customIcon: DesktopShortcuts.folderSymbolOf(root.entry)
                hovered: root.lit
                tokens: ({
                    "container": root.family.accent,
                    "onContainer": root.family.onAccent,
                    "paper": root.family.onCard
                })
                liftScale: 2
                outlineSymbol: root.outline
            }
        }
    }
}
