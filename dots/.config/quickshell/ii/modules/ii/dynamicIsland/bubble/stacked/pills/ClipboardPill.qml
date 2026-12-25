import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.core
import "../../../core/ClipboardKinds.js" as Kinds

/** What was just copied: its kind on the marker - a colour is its own swatch - and the start of it. */
MarkerPill {
    id: copied
    readonly property var source: IslandPolicy.sourceFor(copied.parent, "clipboard")
    readonly property string payload: String(copied.source?.payload ?? "")
    /** Kept while the bubble goes home: the source has already let go of it. */
    property string entry: ""
    onPayloadChanged: if (copied.payload !== "") copied.entry = copied.payload
    readonly property var about: Kinds.describe(copied.entry, Cliphist.classifyEntry(copied.entry), Cliphist.entryIsImage(copied.entry))
    readonly property bool swatch: copied.about.kind === "color"

    symbol: copied.swatch ? "" : copied.source?.fromPhone ? "phonelink" : copied.about.symbol
    shape: copied.swatch ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Slanted
    text: copied.about.preview
    markerColor: copied.swatch ? copied.about.color : Appearance.colors.colPrimary
}
