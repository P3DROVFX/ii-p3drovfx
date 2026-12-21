//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic
//@ pragma Env QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calculator
import qs.calculator.components

ApplicationWindow {
    id: root
    title: "ii Calculator"
    visible: true
    width: 420
    height: 820
    minimumWidth: 360
    minimumHeight: 680
    color: Appearance.windowColor(CalculatorStyle.colBackground)
    onClosing: {
        CalculatorService.flush();
        Qt.quit();
    }
    Component.onCompleted: {
        CalculatorService.activate();
        CalculatorService.go(Quickshell.env("II_CALCULATOR_INITIAL_PAGE") || "calc");
        const encoded = Quickshell.env("II_CALCULATOR_EXPR");
        if (encoded) {
            try {
                CalculatorService.pasteText(decodeURIComponent(encoded));
            } catch (e) {}
        }
        GlobalStates.calculatorAppOpen = true;
        if (CalculatorService.settings.onTop)
            root.frameSwapped.connect(root.pinAfterMap);
    }
    function pinAfterMap() {
        root.frameSwapped.disconnect(root.pinAfterMap);
        CalculatorService.pin();
    }
    IpcHandler {
        target: "calculator"
        function open(page: string): void {
            CalculatorService.go(page);
            root.show();
            root.raise();
            root.requestActivate();
        }
        function openExpr(text: string): void {
            open("calc");
            CalculatorService.clearAll();
            CalculatorService.pasteText(text);
        }
        function quit(): void {
            root.close();
        }
    }
    ScreenFitScale {
        anchors.fill: parent
        screen: root.screen
        minimumScale: 1
        focus: true
        CalculatorAppContent {
            anchors.fill: parent
            focus: true
            onCloseRequested: root.close()
            onCompactRequested: {
                root.showNormal();
                root.width = 420;
                root.height = 820;
            }
        }
    }
}
