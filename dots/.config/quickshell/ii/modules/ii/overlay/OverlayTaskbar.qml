pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas

Rectangle {
    id: root

    property real padding: 8
    property bool settingsMenuOpen: false

    opacity: GlobalStates.overlayOpen ? 1 : 0
    implicitWidth: contentRow.implicitWidth + (padding * 2)
    implicitHeight: contentRow.implicitHeight + (padding * 2)
    color: Appearance.m3colors.m3surfaceContainer
    radius: Appearance.rounding.large
    border.color: Appearance.colors.colOutlineVariant
    border.width: 1

    component FastAnimation: NumberAnimation {
        duration: Appearance.animation.elementMoveFast.duration
        easing.type: Appearance.animation.elementMoveFast.type
        easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
    }

    component BackgroundAnimation: NumberAnimation {
        duration: Appearance.animation.elementMoveFast.duration * 0.2
        easing.type: Appearance.animation.elementMoveFast.type
        easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
    }

    Behavior on opacity { FastAnimation {} }
    Behavior on implicitHeight { FastAnimation {} }
    Behavior on implicitWidth { BackgroundAnimation {} }

    RowLayout {
        id: contentRow
        x: root.padding
        y: root.padding
        spacing: 6

        GearButton {}
        Separator {}
        ListView {
            id: widgetList
            orientation: ListView.Horizontal
            spacing: 4
            implicitWidth: contentWidth
            implicitHeight: contentItem.childrenRect.height
            interactive: false
            clip: true

            Behavior on implicitWidth { FastAnimation {} }

            model: ScriptModel {
                values: OverlayContext.availableWidgets
            }

            add: Transition {
                NumberAnimation {
                    properties: "scale,opacity"
                    from: 0
                    to: 1
                    duration: Appearance.animation.elementMoveFast.duration
                    easing.type: Appearance.animation.elementMoveFast.type
                    easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                }
            }

            remove: Transition {
                NumberAnimation {
                    properties: "scale,opacity"
                    to: 0
                    duration: Appearance.animation.elementMoveFast.duration
                    easing.type: Appearance.animation.elementMoveFast.type
                    easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                }
            }

            displaced: Transition {
                NumberAnimation {
                    properties: "x"
                    duration: Appearance.animation.elementMoveFast.duration
                    easing.type: Appearance.animation.elementMoveFast.type
                    easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                }
            }

            delegate: WidgetButton {
                required property var modelData
                identifier: modelData.identifier
                materialSymbol: modelData.materialSymbol
                iconComponent: modelData.iconComponent ?? null
            }
        }

        Separator {}
        TimeWidget {}

        Separator {
            visible: Battery.available
        }
        BatteryWidget {
            visible: Battery.available
        }
        Separator {}
        GamingModeButton {}
        FullGameModeButton {}
    }

    Rectangle {
        id: settingsPopup
        visible: opacity > 0
        opacity: root.settingsMenuOpen ? 1 : 0

        anchors {
            top: root.bottom
            left: root.left
            topMargin: 8
        }

        width: 260
        implicitHeight: settingsLoader.item ? settingsLoader.item.implicitHeight : 0

        color: Appearance.m3colors.m3surfaceContainer
        radius: Appearance.rounding.large
        border.color: Appearance.colors.colOutlineVariant
        border.width: 1

        scale: root.settingsMenuOpen ? 1 : 0.95
        transformOrigin: Item.Top

        Behavior on opacity { FastAnimation {} }
        Behavior on scale { FastAnimation {} }

        Loader {
            id: settingsLoader
            anchors.fill: parent
            active: root.settingsMenuOpen
            sourceComponent: SettingsMenu {}
        }
    }

    component Separator: Rectangle {
        implicitWidth: 1
        color: Appearance.colors.colOutlineVariant
        Layout.fillHeight: true
        Layout.topMargin: 10
        Layout.bottomMargin: 10
    }

    component TimeWidget: StyledText {
        Layout.alignment: Qt.AlignVCenter
        Layout.leftMargin: 8
        Layout.rightMargin: 6

        text: DateTime.time
        color: Appearance.colors.colOnSurface
        font {
            family: Appearance.font.family.numbers
            variableAxes: Appearance.font.variableAxes.numbers
            pixelSize: 22
        }
    }

    component BatteryWidget: Row {
        id: batteryWidget
        Layout.alignment: Qt.AlignVCenter
        Layout.leftMargin: 6
        Layout.rightMargin: 6
        spacing: 2
        property color colText: Battery.isLowAndUnplugged ? Appearance.colors.colError : Appearance.colors.colOnSurface

        AnimatedMaterialSymbol {
            anchors.verticalCenter: parent.verticalCenter
            fill: 1
            text: Battery.isCharging ? "bolt" : "battery_android_full"
            color: batteryWidget.colText
            iconSize: 24
            animateChange: true
        }

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: Math.round(Battery.percentage * 100) + "%"
            color: batteryWidget.colText
            font {
                family: Appearance.font.family.numbers
                variableAxes: Appearance.font.variableAxes.numbers
                pixelSize: 18
            }
        }
    }

    component WidgetButton: RippleButton {
        required property string identifier
        required property string materialSymbol
        property Component iconComponent: null

        implicitWidth: implicitHeight

        toggled: Persistent.states.overlay.open.includes(identifier)
        altAction: () => OverlayContext.requestCenter(identifier)
        buttonRadius: Appearance.rounding.small

        colBackgroundToggled: Appearance.colors.colSecondaryContainer
        colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
        colRippleToggled: Appearance.colors.colSecondaryContainerActive

        onClicked: {
            const openWidgets = Persistent.states.overlay.open
            Persistent.states.overlay.open = toggled ?
            openWidgets.filter(type => type !== identifier) :
            [...openWidgets, identifier]
        }

        contentItem: Item {
            implicitWidth: 32
            implicitHeight: 32

            MaterialSymbol {
                visible: !parent.parent.iconComponent
                anchors.centerIn: parent
                iconSize: 24
                text: parent.parent.materialSymbol
                color: parent.parent.toggled ?
                Appearance.colors.colOnSecondaryContainer :
                Appearance.colors.colOnSurfaceVariant
            }
            Loader {
                id: brandIcon
                active: !!parent.parent.iconComponent
                anchors.centerIn: parent
                sourceComponent: parent.parent.iconComponent
            }
            Binding {
                target: brandIcon.item
                property: "toggled"
                value: brandIcon.parent.parent.toggled
                when: brandIcon.item !== null
            }
        }
    }

    // Restarts the shell into the gaming mode (apps/gamesHub). Armed first, as the one below.
    component GamingModeButton: RippleButton {
        id: gamingModeButton

        property bool armed: false

        Layout.alignment: Qt.AlignVCenter
        implicitHeight: 40
        implicitWidth: gamingModeRow.implicitWidth + 16
        buttonRadius: Appearance.rounding.small
        toggled: armed
        enabled: !FullGameMode.switching

        colBackgroundToggled: Appearance.colors.colSecondaryContainer
        colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
        colRippleToggled: Appearance.colors.colSecondaryContainerActive

        Behavior on implicitWidth { FastAnimation {} }

        onClicked: {
            if (armed) {
                gamingArmTimeout.stop();
                FullGameMode.enterGamingMode();
            } else {
                armed = true;
                gamingArmTimeout.restart();
            }
        }

        Timer {
            id: gamingArmTimeout
            interval: 4000
            onTriggered: gamingModeButton.armed = false
        }
        Connections {
            target: GlobalStates
            function onOverlayOpenChanged() {
                if (!GlobalStates.overlayOpen)
                    gamingModeButton.armed = false;
            }
        }

        contentItem: Item {
            implicitWidth: gamingModeRow.implicitWidth
            implicitHeight: 32

            Row {
                id: gamingModeRow
                anchors.centerIn: parent
                spacing: 6

                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    iconSize: 24
                    text: "stadia_controller"
                    fill: gamingModeButton.armed ? 1 : 0
                    color: gamingModeButton.armed ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurfaceVariant
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: gamingModeButton.armed
                    text: Translation.tr("Restart into gaming mode?")
                    color: Appearance.colors.colOnSecondaryContainer
                    font.pixelSize: Appearance.font.pixelSize.small
                }
            }
        }

        StyledToolTip {
            text: Translation.tr("Gaming mode: your library of games in place of the desktop")
        }
    }

    // Swaps the whole shell for the game mode shell (services/FullGameMode.qml). Entering
    // kills every other module, so the first click only arms it; leaving is one click.
    component FullGameModeButton: RippleButton {
        id: gameModeButton

        property bool armed: false
        readonly property bool showLabel: armed || FullGameMode.running || FullGameMode.switching

        Layout.alignment: Qt.AlignVCenter
        implicitHeight: 40
        implicitWidth: gameModeRow.implicitWidth + 16
        buttonRadius: Appearance.rounding.small
        toggled: FullGameMode.running || armed
        enabled: !FullGameMode.switching

        colBackgroundToggled: armed ? Appearance.colors.colErrorContainer : Appearance.colors.colSecondaryContainer
        colBackgroundToggledHover: armed ? Appearance.colors.colErrorContainerHover : Appearance.colors.colSecondaryContainerHover
        colRippleToggled: armed ? Appearance.colors.colErrorContainerActive : Appearance.colors.colSecondaryContainerActive

        Behavior on implicitWidth { FastAnimation {} }

        onClicked: {
            if (FullGameMode.running) {
                FullGameMode.exit();
            } else if (armed) {
                armTimeout.stop();
                FullGameMode.enter();
            } else {
                armed = true;
                armTimeout.restart();
            }
        }

        Timer {
            id: armTimeout
            interval: 4000
            onTriggered: gameModeButton.armed = false
        }
        Connections {
            target: GlobalStates
            function onOverlayOpenChanged() {
                if (!GlobalStates.overlayOpen)
                    gameModeButton.armed = false;
            }
        }

        contentItem: Item {
            implicitWidth: gameModeRow.implicitWidth
            implicitHeight: 32

            Row {
                id: gameModeRow
                anchors.centerIn: parent
                spacing: 6

                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    iconSize: 24
                    text: FullGameMode.running ? "logout" : "sports_esports"
                    fill: gameModeButton.toggled ? 1 : 0
                    color: gameModeButton.armed ? Appearance.colors.colOnErrorContainer
                        : gameModeButton.toggled ? Appearance.colors.colOnSecondaryContainer
                        : Appearance.colors.colOnSurfaceVariant
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: gameModeButton.showLabel
                    text: FullGameMode.switching ? Translation.tr("Switching…")
                        : FullGameMode.running ? Translation.tr("Exit game mode")
                        : Translation.tr("Close the shell for gaming?")
                    color: gameModeButton.armed ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnSecondaryContainer
                    font.pixelSize: Appearance.font.pixelSize.small
                }
            }
        }

        StyledToolTip {
            text: FullGameMode.running
                ? Translation.tr("Bring back the full shell")
                : Translation.tr("Full game mode: unloads every module except this overlay to free RAM")
        }
    }

    component GearButton: MaterialSymbol {
        Layout.alignment: Qt.AlignVCenter
        Layout.leftMargin: 4
        Layout.rightMargin: 4

        iconSize: 22
        text: "settings"
        fill: root.settingsMenuOpen ? 1 : 0
        color: Appearance.colors.colOnSurfaceVariant

        MouseArea {
            anchors.centerIn: parent
            width: parent.width + 8
            height: parent.height + 8
            cursorShape: Qt.PointingHandCursor
            onClicked: root.settingsMenuOpen = !root.settingsMenuOpen
        }
    }


    component SettingsMenu: Item {
        implicitHeight: Math.min(menuContent.implicitHeight + 16, 340)
        implicitWidth: 260

        ScrollView {
            id: menuScrollView
            anchors {
                fill: parent
                topMargin: 8
                bottomMargin: 8
            }
            clip: true
            contentWidth: -1

            Column {
                id: menuContent
                width: 260
                leftPadding: 8
                rightPadding: 8
                spacing: 2

                Repeater {
                    model: Object.keys(OverlayContext.widgetSymbols).map(key => ({
                        identifier: key,
                        materialSymbol: OverlayContext.widgetSymbols[key],
                        widgetName: key.replace(/([A-Z])/g, ' $1').trim().replace(/^\w/, c => c.toUpperCase())
                    }))

                    delegate: SettingsMenuItem {
                        required property var modelData
                        identifier: modelData.identifier
                        materialSymbol: modelData.materialSymbol
                        widgetName: modelData.widgetName
                    }
                }

                TouchpadScrollHandler {
                    flickable: menuScrollView.contentItem
                }
            }
        }
    }

    component SettingsMenuItem: RippleButton {
        required property string identifier
        required property string materialSymbol
        required property string widgetName

        property bool isActive: Config.options.overlay.buttons.includes(identifier)

        width: 244
        height: 36

        toggled: isActive
        buttonRadius: Appearance.rounding.small

        colBackgroundToggled: Appearance.colors.colSecondaryContainer
        colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
        colRippleToggled: Appearance.colors.colSecondaryContainerActive

        onClicked: {
            const buttons = Config.options.overlay.buttons
            Config.options.overlay.buttons = isActive ?
            buttons.filter(id => id !== identifier) :
            [...buttons, identifier]
        }

        contentItem: RowLayout {
            spacing: 8
            anchors {
                fill: parent
                leftMargin: 12
                rightMargin: 12
            }

            MaterialSymbol {
                Layout.alignment: Qt.AlignVCenter
                iconSize: 20
                text: parent.parent.materialSymbol
                color: parent.parent.isActive ?
                Appearance.colors.colOnSecondaryContainer :
                Appearance.colors.colOnSurfaceVariant
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                text: parent.parent.widgetName
                elide: Text.ElideRight
                color: parent.parent.isActive ?
                    Appearance.colors.colOnSecondaryContainer :
                    Appearance.colors.colOnSurface
                font.pixelSize: Appearance.font.pixelSize.small
            }

            MaterialSymbol {
                Layout.alignment: Qt.AlignVCenter
                iconSize: 18
                text: "star"
                fill: parent.parent.isActive ? 1 : 0
                color: parent.parent.isActive ?
                Appearance.colors.colOnSecondaryContainer :
                Appearance.colors.colOnSurfaceVariant
            }
        }
    }
}
