import QtQuick
import QtTest
import "../../modules/common/functions/InterfaceDirection.js" as Direction

TestCase {
    name: "InterfaceDirection"
    when: windowShown

    property string locale: "en_US"
    property string mode: "auto"
    readonly property bool rtl: Direction.resolve(mode, Direction.isArabic(locale))

    Row {
        id: row
        LayoutMirroring.enabled: rtl
        LayoutMirroring.childrenInherit: true
        Item { id: icon; width: 20; height: 20 }
        Text {
            id: label
            width: 300
            property string source: "Firefox"
            text: Direction.menuLabel(source, rtl)
        }
    }

    function test_languageSwitch() {
        verify(!rtl);
        tryCompare(icon, "x", 0);
        for (const code of ["ar", "ar_SA", "ar-EG", "AR_MA"]) {
            locale = code;
            verify(rtl);
            tryCompare(icon, "x", label.width);
            for (const title of ["Firefox", "تم تثبيت Firefox بنجاح.", "فتح Visual Studio Code", "إِعْدَادَاتُ اللُّغَةِ"]) {
                label.source = title;
                tryCompare(label, "effectiveHorizontalAlignment", Text.AlignRight);
                compare(label.text.replace(/[\u200f\u2066\u2069]/g, ""), title);
            }
        }
        mode = "ltr";
        verify(!rtl);
        compare(label.text, label.source);
        locale = "pt_BR";
        mode = "rtl";
        verify(rtl);
        mode = "auto";
        verify(!rtl);
        tryCompare(icon, "x", 0);
    }

    function test_layoutOverrides() {
        for (const fallback of [true, false]) {
            compare(Direction.resolve("auto", fallback), fallback);
            compare(Direction.resolve("ltr", fallback), false);
            compare(Direction.resolve("rtl", fallback), true);
            compare(Direction.sidebar("default", fallback), fallback ? "inverted" : "default");
            compare(Direction.sidebar("standard", fallback), "default");
            for (const side of ["left", "right", "inverted"])
                compare(Direction.sidebar(side, fallback), side);
        }
    }

    function test_mixedLabels() {
        compare(Direction.menuLabel("فتح Visual Studio Code!", true), "\u200fفتح \u2066Visual Studio Code\u2069!");
        compare(Direction.menuLabel("Ctrl+Shift+P", true), "\u200f\u2066Ctrl+Shift+P\u2069");
        compare(Direction.menuLabel("", true), "");
        compare(Direction.menuLabel("<b>Firefox</b>", true), "<b>Firefox</b>");
        verify(!Direction.isArabic("arn_CL"));
    }
}
