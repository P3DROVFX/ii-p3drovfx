pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.calculator.components
// Opened by address below: stock Quickshell finds what these folders use only if they are imported.
import qs.calculator.pages as PageFiles
import QtQuick.Window
import Quickshell

FocusScope {
    id: root
    signal closeRequested
    signal compactRequested
    readonly property bool wide: width >= CalculatorStyle.wideMin
    property bool preferExpanded: autoExpand
    readonly property bool expanded: preferExpanded && (page !== "calc" || width >= 1010)
    readonly property bool autoExpand: width >= CalculatorStyle.expandedMin
    onAutoExpandChanged: preferExpanded = autoExpand
    readonly property string page: CalculatorService.page
    readonly property bool searching: Window.window?.activeFocusItem?.objectName === "historySearch"
    readonly property var keyMap: ({"*":"×", "x":"×", "/":"÷", "-":"−", ",":"."})
    readonly property var science: ({
            "s": "sin(",
            "c": "cos(",
            "t": "tan(",
            "l": "ln(",
            "g": "log(",
            "r": "√(",
            "p": "π",
            "e": "e"
        })
    readonly property string subtitle: {
        if (page === "history")
            return CalculatorService.countText + " · " + CalculatorService.pinText;
        if (page === "settings")
            return Translation.tr("Applies to every calculator window");
        if (page === "convert")
            return Translation.tr(CalculatorService.category.name) + " · " + Translation.tr("%1 to %2").arg(CalculatorStyle.unitName(CalculatorService.conversion.from[0])).arg(CalculatorStyle.unitName(CalculatorService.conversion.to[0]));
        return Translation.tr("Scientific") + " · " + (CalculatorService.settings.angle === "deg" ? Translation.tr("Degrees") : Translation.tr("Radians")) + " · " + Translation.tr("%1 in history").arg(CalculatorService.history.length);
    }
    function escapePressed() {
        if (CalculatorService.overlay)
            CalculatorService.cancelOverlay();
        else if (CalculatorService.query)
            CalculatorService.setQuery("");
        else
            closeRequested();
    }
    function handle(e) {
        const enter = e.key === Qt.Key_Return || e.key === Qt.Key_Enter;
        if (e.key === Qt.Key_Escape) {
            escapePressed();
            return true;
        }
        if (e.modifiers & Qt.ControlModifier) {
            if (e.key === Qt.Key_W || e.key === Qt.Key_Q) {
                closeRequested();
                return true;
            }
            if (CalculatorService.overlay)
                return true;
            if (e.key >= Qt.Key_1 && e.key <= Qt.Key_4) {
                CalculatorService.go(CalculatorStyle.ids[e.key - Qt.Key_1]);
                return true;
            }
            if (e.key === Qt.Key_F) {
                CalculatorService.go("history");
                body.item.focusSearch();
                return true;
            }
            if (searching)
                return false;
            if (e.key === Qt.Key_C) {
                if (page === "calc")
                    CalculatorService.copyResult();
                if (page === "convert")
                    CalculatorService.copyConverted();
                return true;
            }
            if (e.key === Qt.Key_V) {
                CalculatorService.pasteText(Quickshell.clipboardText);
                return true;
            }
            return false;
        }
        if (CalculatorService.overlay) {
            if (enter && CalculatorService.overlay === "confirmClear")
                CalculatorService.confirmClear();
            return enter;
        }
        if (searching) {
            if (enter && CalculatorService.rows.length) {
                CalculatorService.useHistory(CalculatorService.rows[0].entry.id);
                body.forceActiveFocus();
            }
            return enter;
        }
        if (!["calc", "convert"].includes(page) || e.modifiers & Qt.AltModifier)
            return false;
        let k = e.key === Qt.Key_Backspace ? "⌫" : e.key === Qt.Key_Delete ? "AC" : enter ? "=" : e.text;
        if (!k)
            return false;
        k = keyMap[k] || k;
        if (page === "convert") {
            if (k === "−")
                k = "±";
            if (!/^(AC|⌫|±|[.0-9])$/.test(k))
                return false;
            CalculatorService.convPress(k);
        } else {
            if ((wide || CalculatorService.mode === "sci") && science[k])
                k = science[k];
            else if (!/^(AC|⌫|[0-9.×÷−+^%=!()])$/.test(k))
                return false;
            CalculatorService.press(k);
        }
        CalculatorService.highlight(k);
        return true;
    }
    Keys.onPressed: event => {
        event.accepted = handle(event);
    }
    Keys.onReleased: event => {
        if (!event.isAutoRepeat)
            CalculatorService.highlight("");
    }
    Connections {
        target: root.Window.window
        function onActiveChanged() {
            CalculatorService.highlight("");
        }
    }
    Loader {
        id: sound
        active: CalculatorService.settings.sounds
        source: "components/CalcKeySound.qml"
    }
    Connections {
        target: CalculatorService
        function onSound() {
            if (sound.item)
                sound.item.play();
        }
    }
    Item {
        anchors.fill: parent
        enabled: !CalculatorService.overlay
        RowLayout {
            visible: root.wide
            x: 12
            y: 4
            height: 64
            width: parent.width - 24
            spacing: 8
            CalcIconButton {
                symbol: root.expanded ? "menu_open" : "menu"
                title: root.expanded ? Translation.tr("Collapse sidebar") : Translation.tr("Expand sidebar")
                onClicked: {
                    const expand = !root.expanded;
                    if (root.width < 1010 && root.page === "calc" && expand)
                        root.Window.window.width = CalculatorStyle.expandedMin;
                    root.preferExpanded = expand;
                }
            }
            Column {
                Layout.fillWidth: true
                CalcText {
                    text: CalculatorStyle.titles[CalculatorStyle.ids.indexOf(root.page)]
                    size: 30
                    weight: 650
                }
                CalcText {
                    width: parent.width
                    text: root.subtitle
                    size: 14
                    color: CalculatorStyle.colSubtext
                }
            }
            CalcIconButton {
                symbol: "close_fullscreen"
                title: Translation.tr("Compact window")
                onClicked: root.compactRequested()
            }
            CalcIconButton {
                symbol: "close"
                title: Translation.tr("Close")
                onClicked: root.closeRequested()
            }
        }
        Loader {
            id: rail
            active: root.wide
            x: 12
            y: 68
            height: parent.height - 80
            width: root.expanded ? 228 : 76
            sourceComponent: CalcRail {
                expanded: root.expanded
                page: root.page
                count: CalculatorService.history.length
                onNavigate: target => CalculatorService.go(target)
            }
        }
        Loader {
            id: body
            focus: true
            x: root.wide ? rail.width + 24 : 12
            y: root.wide ? 68 : 12
            width: parent.width - x - 12
            height: parent.height - y - (root.wide ? 12 : root.page === "settings" ? 0 : CalculatorStyle.navInset + CalculatorStyle.gap)
            readonly property var pages: ({
                    calc: "CalculatorPage",
                    history: "HistoryPage",
                    convert: "ConvertPage",
                    settings: "SettingsPage"
                })
            source: "pages/" + pages[root.page] + ".qml"
            onLoaded: item.wide = Qt.binding(() => root.wide)
        }
        Loader {
            anchors.top: body.top
            anchors.bottom: body.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            enabled: false
            active: !root.wide && root.page === "settings" && GraphicsInfo.api !== GraphicsInfo.Software
            sourceComponent: CalcNavBlur {
                viewport: body
                coveredHeight: CalculatorStyle.navInset
            }
        }
        Loader {
            active: !root.wide
            x: 12
            y: parent.height - CalculatorStyle.navInset
            width: parent.width - 24
            height: CalculatorStyle.navHeight
            sourceComponent: CalcNavBar {
                page: root.page
                count: CalculatorService.history.length
                countText: CalculatorService.countText
                onNavigate: target => CalculatorService.go(target)
            }
        }
    }
    Loader {
        id: overlay
        active: !!CalculatorService.overlay
        focus: active
        anchors.fill: parent
        sourceComponent: Rectangle {
            color: Qt.alpha(CalculatorStyle.colOnSurface, 0.32)
            MouseArea {
                anchors.fill: parent
                onClicked: CalculatorService.cancelOverlay()
                onWheel: event => event.accepted = true
            }
            Loader {
                anchors.fill: parent
                sourceComponent: CalculatorService.overlay === "confirmClear" ? confirm : picker
            }
        }
    }
    Component {
        id: confirm
        Item {
            CalcConfirmDialog {
                anchors.centerIn: parent
                width: Math.min(348, parent.width - 72)
                count: CalculatorService.removable
                pinned: CalculatorService.pinned
                onCancel: CalculatorService.cancelOverlay()
                onClear: CalculatorService.confirmClear()
            }
        }
    }
    Component {
        id: picker
        Item {
            CalcUnitSheet {
                wide: root.wide
                width: wide ? 320 : parent.width
                readonly property Item anchorItem: body.item?.pickerAnchor ?? null
                readonly property point pos: anchorItem ? anchorItem.mapToItem(root, anchorItem.width, anchorItem.height) : Qt.point(0, 0)
                x: wide ? Math.max(12, Math.min(parent.width - width - 12, pos.x - width)) : 0
                y: wide ? Math.max(12, Math.min(parent.height - height - 12, pos.y + 4)) : parent.height - height
                category: CalculatorService.category
                from: CalculatorService.overlay === "unitFrom"
                current: from ? CalculatorService.convFrom : CalculatorService.convTo
                other: from ? CalculatorService.convTo : CalculatorService.convFrom
                onPicked: i => CalculatorService.pickUnit(i)
                onCancel: CalculatorService.cancelOverlay()
            }
        }
    }
}
