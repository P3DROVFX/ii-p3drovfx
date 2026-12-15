pragma ComponentBehavior: Bound

import QtQuick
import "logic/TeText.js" as TeText

/**
 * Document state model — one instance per open tab (§5.2).
 * Only TeStore mutates these fields; UI components treat them as read-only.
 */
QtObject {
    id: doc

    property int docId: 0
    property string path: ""
    property string canonicalPath: ""
    property string displayName: "Untitled"
    property bool isEmptyTab: false

    // Explicit state machine (§5.4):
    //   "Loading" | "Clean" | "Dirty" | "Saving" | "SaveFailed" | "LoadFailed"
    property string state: "Clean"
    property bool readOnly: false
    property string eol: "lf"          // "lf" | "crlf"
    property bool bom: false
    property bool largeFile: false

    property int revision: 0
    property int savedRevision: 0
    readonly property bool dirty: revision !== savedRevision
    property int savedLength: 0
    property string savedText: ""      // only stored for files <= 2 MB (§5.5)

    property real diskMtimeMs: 0
    property bool externalChange: false
    property string externalDiskText: ""
    property bool compareActive: false
    property bool deletedOnDisk: false

    // Active banner (at most one per document, §8.5)
    // bannerKind: "" | "conflict" | "deleted" | "warning" | "error"
    property string bannerKind: ""
    property string bannerTitle: ""
    property string bannerMessage: ""

    property string mode: "write"      // "write" | "split" | "read"
    property int cursor: 0
    property int selectionStart: 0
    property int selectionEnd: 0
    property real scrollY: 0

    property bool live: false
    property bool undoClearedNotice: false
    property string textSnapshot: ""

    // Derived metadata updated on idle (400 ms)
    property var outline: []           // [{ level, title, line }]
    property var lineStarts: [0]
    property int wordCount: 0
    property int line: 1
    property int column: 1

    // Internal save serialization flags
    property bool saveQueued: false
    property int savingRevision: -1
    property string pendingSaveContent: ""

    readonly property string formatLabel: TeText.formatLabelForPath(path)
    readonly property bool isMarkdown: TeText.isMarkdownPath(path)
    readonly property string encodingLabel: (bom ? "UTF-8 BOM" : "UTF-8") + " · " + (eol === "crlf" ? "CRLF" : "LF")
}
