pragma Singleton
import Quickshell

/**
 * The bar popup on screen, for the next one to pick its card up from. Each popup
 * keeps its own window; what travels is the card's rect and speed, so going from
 * one widget to the next reads as a single surface gliding along the bar.
 */
Singleton {
    id: root

    property var current: null

    /**
     * Whether a card lies over that screen's bar, for the style that covers it. The
     * pointer is on the card then, so auto-hide has to be told to keep the bar: the card
     * closes back into its widget.
     */
    function coversBarOn(screenName: string): bool {
        return screenName !== "" && (root.current?.motion?.style.overWidget ?? false) && root.current.screenName === screenName;
    }

    /** The popup whose card `popup` can take over, or null. */
    function candidateFor(popup: var): var {
        const other = root.current;
        if (!other || other === popup || !other.yieldsCard || !popup.motion.style.handoff || other.screenName !== popup.screenName)
            return null;
        return other.motion.styleName === popup.motion.styleName && other.motion.springs.lead > 0.2 ? other : null;
    }
    function release(popup: var): void {
        if (root.current === popup)
            root.current = null;
    }
}
