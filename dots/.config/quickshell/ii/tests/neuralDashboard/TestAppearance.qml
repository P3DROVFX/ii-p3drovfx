pragma Singleton
import QtQuick

QtObject {
    property real animMultiplier: 0
    property var sizes: ({ elevationMargin: 8, minimumTouchTarget: 42 })
    property bool dark: true
    property bool reducedMotion: true
    property var colors: ({
        colLayer3: "#4a3d52", colOnLayer3: "#eee6f6", colShadow: "#44000000", colOnLayer0: "#eee6f6", colLayer2Active: "#483950", colLayer2Hover: "#46354f",
        colSubtext: "#c2b9cf", colSecondaryContainerActive: "#564365", colOnSurface: dark ? "#ece1ef" : "#201a22", colOnSurfaceVariant: dark ? "#cfc1d2" : "#524858",
        colPrimary: dark ? "#d8b7ff" : "#70448b", colOnPrimary: dark ? "#452463" : "#ffffff",
        colPrimaryContainer: dark ? "#58367c" : "#eddcff", colOnPrimaryContainer: dark ? "#eedcff" : "#2b0c44",
        colSecondary: dark ? "#d4bfd9" : "#665773", colSecondaryContainer: dark ? "#504255" : "#eaddf0",
        colOnSecondaryContainer: dark ? "#f4e3fc" : "#3a2a42", colSecondaryContainerHover: dark ? "#645069" : "#e0cbed",
        colTertiary: dark ? "#fab4bf" : "#874c53", colOnTertiary: dark ? "#492133" : "#ffffff",
        colError: dark ? "#ffb4ab" : "#ba1a1a", colOutline: "#978b9c",
        colLayer1Active: "#302835", colLayer1Hover: "#4b4051", colLayer2: "#322b37", colOnLayer2: "#e4d8f1"
    })
    property var m3colors: ({
        m3surfaceContainerLow: dark ? "#1e1821" : "#fbf6fc", darkmode: dark, m3shadow: "#000000", m3surfaceContainerLowest: dark ? "#151017" : "#ffffff",
        m3primary: colors.colPrimary, m3onBackground: colors.colOnSurface,
        m3inverseSurface: dark ? "#eee8ee" : "#322f35", m3inversePrimary: dark ? "#6b4882" : "#dab8fc",
        m3inverseOnSurface: dark ? "#39343e" : "#f6edf8", m3success: "#73a777", m3onSuccess: "#315137"
    })
    property var font: ({
        family: { title: "Google Sans Flex", main: "Google Sans Flex", numbers: "Google Sans Flex", iconMaterial: "Material Symbols Rounded" },
        variableAxes: { titleRounded: { wght: 550, ROND: 100 }, main: { wght: 450, wdth: 100, ROND: 100 } },
        pixelSize: { smallest: 10, smaller: 12, smallie: 13, small: 15, normal: 16, large: 17, larger: 19, huge: 22, hugeass: 23 }
    })
    property var rounding: ({ unsharpenmore: 6, verysmall: 8, small: 12, normal: 17, large: 24, verylarge: 32, full: 9999, scale: 1 })
    property Component number: Component { NumberAnimation { duration: 0 } }
    property Component colorAnimation: Component { ColorAnimation { duration: 0 } }
    property var animationCurves: ({ standardDecel: [0.2, 0.8, 0.3, 1, 1, 1] })
    property var motion: ({ numberAnimation: number, colorAnimation: colorAnimation, duration: 140, type: Easing.BezierSpline, bezierCurve: animationCurves.standardDecel })
    property var animation: ({ elementMove: motion, elementMoveFast: motion, elementMoveEnter: motion, elementMoveSnap: motion, elementResize: motion, clickBounce: motion })
}
