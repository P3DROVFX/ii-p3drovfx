# Bar popup motion

One clock moves everything in a bar popup: the card, the glide from one widget to the
next, a change of content size and the sections inside.

| File | Role |
|---|---|
| `PopupMotionStyles.js` | The styles as data: springs, delays, offsets. A tweak is a number here. |
| `PopupMotionMath.js` | Springs and geometry, pure functions (`tests/popup_motion.test.cjs`). |
| `PopupMotion.qml` | The clock. |
| `PopupStage.qml` | Draws the card and holds the content. No window, so it runs in a preview too. |
| `PopupHandoff.qml` | Hands the card of one popup to the next. |
| `PopupSection.qml` | Lets a section of the body take part. |
| `../StyledPopup.qml` | Decides when the popup is open and where its window goes. |

`Config.options.bar.tooltips.popupMotion` picks the style:

- `seamless` (default): pours out of the bar, spreads, and glides between widgets.
- `bounce`: pops out of a point on the widget; the sections land after it.
- `morph`: the widget becomes the popup and covers the bar, like the dock's popups. It takes
  the pointer from the bar while open, so it suits click to show.

`Appearance.animMultiplier` scales all of it and `Appearance.reducedMotion` skips it.

## Migrating a popup

A popup that still runs its own entrances (`startAnim`, `popupOpenProgress`) works as it
always did. To hand its sections to the engine, give each one a place in the order:

```qml
StyledPopup {
    id: root

    ColumnLayout {
        HeroCard {
            PopupSection { popup: root; order: 0 }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 92
            PopupSection { popup: root; order: 1 }
        }
    }
}
```

and delete what it replaces: `opacity: 0`, `scale: 0.85`, the `Translate`, its animation, the
delays and the resets at `popupOpenProgress === 0`. Keep `startAnim` where it animates data,
like a battery level.

- `PopupSection` owns the `opacity` and `transform` of what it sits in. A card that needs
  either for itself goes inside an `Item`.
- Migrate all the sections of a popup at once. With at least one `PopupSection` the popup can
  turn around halfway through closing, and the callbacks of an old entrance would then land on
  the second opening.
- For `morph`, `faceSlot` says where the widget's drawing lands in the card, and `faceItem`,
  `originColor` and `originRadius` describe the widget when the defaults are not right.
