import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/**
 * A switch whose value is owned by something else - a Hyprland option, a device override, a
 * window rule - rather than by the switch.
 *
 * The value goes in through `switchOn` and the request comes out through `requested`. A switch
 * flips itself when clicked, which breaks whatever its `checked` was bound to, so the binding is
 * put back after every click: a write that is refused snaps the switch back, which is the honest
 * outcome.
 *
 * The line under the title says what the current state does, and the pill says who set it.
 */
AppSettingRow {
    id: root

    property string text: ""
    property string buttonIcon: ""

    /// What the switch shows. Bind it to wherever the truth actually lives.
    property bool switchOn: false

    /// The state the user just asked for.
    signal requested(bool wanted)

    /// What the row does whichever way it is set. `textOn` and `textOff` replace it while the
    /// switch is on or off.
    property string about: ""
    property string textOn: ""
    property string textOff: ""
    /// A small pill before the switch. The hub puts who set the option in it.
    property string badgeText: ""

    /**
     * Keeps the line under the title in basic mode.
     *
     * A page where every row carries a sentence is a page nobody reads, so the sentence is part
     * of advanced mode, and a row sets this only when its title genuinely cannot be understood
     * on its own.
     */
    property bool alwaysExplain: false
    readonly property bool explains: root.alwaysExplain || Config.options.hyprland.advancedSettings

    title: root.text
    symbol: root.buttonIcon
    description: !root.explains ? "" : ((root.switchOn ? root.textOn : root.textOff) || root.about)
    clickable: true
    onClicked: root.requested(!root.switchOn)

    HyprBadge {
        text: root.badgeText
    }

    StyledSwitch {
        id: control
        checked: root.switchOn
        onToggled: {
            root.requested(control.checked);
            control.checked = Qt.binding(() => root.switchOn);
        }
    }
}
