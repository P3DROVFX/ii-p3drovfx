pragma Singleton
import QtQuick
import qs.modules.common

QtObject {
    property string currentScheme: "default"
    readonly property color textColorOnBg: Appearance.colors.colOnSurface
    readonly property color accentColor: Appearance.colors.colPrimary
    readonly property color cardBgColor: Appearance.m3colors.m3surfaceContainerLow
    function tintBackground(c) { return c }
    function getOnAccentColor(scheme) { return Appearance.colors.colOnPrimary }
}
