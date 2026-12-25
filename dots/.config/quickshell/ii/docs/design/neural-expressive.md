# Neural Expressive in ii

Use this guide to build a live, theme-aware surface like the update card in
**Settings → About & Updates**. Build it from the ready-made `Neural*`
components in `qs.modules.common.widgets`, described in
[section 3](#3-use-the-components). For a complete example with status and
service state, read
[`UpdateHero`](../../modules/settings/configs/about/UpdateHero.qml).

“Neural Expressive” is the name used here for this shell's interpretation of
the [Gemini visual reference](https://blog.google/innovation-and-ai/products/gemini-app/next-evolution-gemini-app/)
and the [ii tools launch artwork](../../scripts/apps/render_iitools_launch_banner.py).
The measurements, shader and interaction rules below belong to ii. Use
[Material 3 Expressive](material3-expressive.md) for the shell's general visual
language and [Settings Expressive](settings-expressive.md) for page structure.

| If you want to… | Start here |
| --- | --- |
| Plan the layout and palette | [Resting state](#1-design-the-resting-state-first) |
| Add a lit button or card | [Components](#3-use-the-components) |
| Locate a file | [Source map](#2-find-the-code-that-owns-a-change) |
| Tune the light, diffusion or halftone | [Shader walkthrough](#4-paint-the-blur-and-the-dots) |
| Add hover, press or busy feedback | [Interaction and motion](#5-connect-pointer-keyboard-and-task-state) |
| Fix a hard edge | [Clip and mask diagnosis](#6-diagnose-a-clipped-glow) |
| Ship a change | [Shader build](#7-build-and-verify-the-shader) and [validation](#8-validation-for-contributors-and-agents) |

## 1. Design the resting state first

A good resting state reads in order even with all animation disabled. On this
card the user first identifies the installation, then reads its status, then
chooses an action. Reserve the strongest contrast for that action.

- **Keep the middle quiet.** Start with a single deep or pale surface. Anchor two
  pools of light to the lower edges. Let the right pool spread farther inward.
  A small wash in the upper left balances the title. Keep the silhouette of
  any underlying shape indistinct.
- **Use different footprints for light and texture.** A pool can extend well
  beyond its patch of dots. The largest dots live inside the patch, then
  shrink to nothing. Leave some illuminated areas completely smooth.
- **Keep a solid core in every control.** Light can soften a few arcs of a
  button. The remaining edge, the fill under its label and its hit area must
  stay easy to identify. Vary the lit arcs between neighboring buttons.
- **Give the artwork a role.** The ii-p3drovfx mark already has its own circular
  silhouette. Place it directly on the card. Reserve the Material shape behind
  the mark for other forks. A custom remote gets a neutral hub symbol.
- **Use the treatment sparingly.** An update, a featured action or a live task
  can justify a large surface. A column of preference rows needs stable fills
  and easy scanning. Avoid repeating this effect on every setting.
- **Keep promotion separate.** The ii tools artwork is a generated image with
  one destination. The update card contains real QML controls. The promotion
  has its own “Featured” heading with a campaign symbol, 22 extra logical pixels
  above the section, 8 between heading and artwork, and 8 extra below. Hide
  the section as a unit when the phone policy disables it.

### Palette and hierarchy

Use the current `Appearance` values. A blue preview is one palette, never a
reason to embed blue or white constants. These are the choices in UpdateHero.

| Element | Surface or type | Foreground or emphasis |
| --- | --- | --- |
| Card | `m3surfaceContainerLowest`, mixed with `m3shadow` in dark mode | `colOnSurface` text, primary light, primary or on-primary dots |
| Title | Title family, rounded axes, weight 880, width 118 | `huge + 22` on desktop and `huge + 10` in compact mode |
| Branch | Primary at 16% alpha, 28 high | Branch icon and name, with full text on truncation |
| Last check | On-surface at 8% alpha, 28 high | History icon, local day and month, separator and configured time |
| Update | Inverse surface, lightness 0.98 in dark mode | Inverse primary, rounded weight 810, width 145, size `larger`, no icon |
| Other actions | Secondary container | On-secondary-container label with a leading icon |
| Missing required packages | Error container | On-error-container and warning icon |

Keep the full localized timestamp in the history tooltip. The branch pill
already identifies the channel. Omit the hash and channel marketing tag here.
The short Update tooltip tells the user where they confirm. It uses
`smaller - 1` and wraps at 240 logical pixels. Localize the sentence through
`Translation.tr` and leave the global tooltip style alone.

### Measure before wrapping

The card has natural height. At widths below 720, the inset drops from 30 to
20, the logo moves to the top right, and actions may use the full width below
it. The title elides, the branch moves to a new line when needed, and status
metadata flows. A new line must push later content down.

Actions are 50 high with 8 gaps. Measure the visible controls, including
localized labels and padding. Prefer one row, then two columns, then one
column. When three actions use a two-column grid, Update spans both columns.
The primary width is `max(192, updateLabel.implicitWidth + 2 * 15)`. Measure
the actual variable-font label by ID. A generic content item can report an
outdated width after the language or the update state changes. Test both
“Update” and “Update now”, including the longer Portuguese versions.

## 2. Find the code that owns a change

| File | Responsibility |
| --- | --- |
| [AboutConfig.qml](../../modules/settings/configs/AboutConfig.qml) | Wires actions, page gutters, changelog, promotion and window closure |
| [UpdateHero.qml](../../modules/settings/configs/about/UpdateHero.qml) | Layout, fork identity, status text and the service state it hands to the card |
| [NeuralCard.qml](../../modules/common/widgets/NeuralCard.qml) | Lit card, task light, its ending, background click and fallback fill |
| [NeuralButton.qml](../../modules/common/widgets/NeuralButton.qml) | Tones, arcs that follow the pointer, press, busy light and icon motion |
| [NeuralGroup.qml](../../modules/common/widgets/NeuralGroup.qml) | Passing light between neighboring buttons |
| [NeuralPill.qml](../../modules/common/widgets/NeuralPill.qml) | Small fact with an icon and a tooltip |
| [NeuralOrbit.qml](../../modules/common/widgets/NeuralOrbit.qml) | Clock for the light on an outline: loop, fade and single turn |
| [NeuralSurface.qml](../../modules/common/widgets/NeuralSurface.qml) | Shared shader host, geometry, edge path and theme motion |
| [neural.frag](../../modules/common/widgets/shaders/neural.frag) | Signed distance, light, dot masks, local diffusion and compositing |
| [neural.frag.qsb](../../modules/common/widgets/shaders/neural.frag.qsb) | Compiled shader loaded at runtime |
| [RippleButton.qml](../../modules/common/widgets/RippleButton.qml) and [RippleButtonWithIcon.qml](../../modules/common/widgets/RippleButtonWithIcon.qml) | Input, focus, ripple, pressure, scale, radius and content |
| [ContentPage.qml](../../modules/common/widgets/ContentPage.qml) and [SettingsWindow.qml](../../SettingsWindow.qml) | Scroll clip, fade texture, viewport mask and side gutters |
| [ShellUpdates.qml](../../services/ShellUpdates.qml) | Check lifecycle, timeout and detached terminal launch |
| [Appearance.qml](../../modules/common/Appearance.qml) | Typography, palette, radii, animation durations and reduced motion |

The shared surface owns paint only. It has no dependency on Settings, update
services or a specific icon. Keep service calls, input handling and text in
the host. This lets an unrelated widget use the same shader without loading
the About page.

## 3. Use the components

Everything is in `qs.modules.common.widgets`. The components read their
colors, radii and durations from `Appearance`, follow reduced motion, and fall
back to solid fills without shader support. Set only what differs.

| Component | Use it for |
| --- | --- |
| `NeuralButton` | An action |
| `NeuralCard` | One featured task. It is also a `NeuralGroup`. |
| `NeuralGroup` | A set of buttons outside a card that should pass light to each other |
| `NeuralPill` | A short fact, such as a branch or a date |
| `NeuralSurface`, `NeuralOrbit` | Building a new kind of lit control |

A lone button needs a label and an action:

```qml
NeuralButton {
    mainText: Translation.tr("Save")
    materialIcon: "save"
    onClicked: save()
}
```

A card for a task needs `busy` and `outcome`. The light circles it while the
task runs, then shows how it ended:

```qml
NeuralCard {
    id: card
    Layout.fillWidth: true
    implicitHeight: content.implicitHeight + 48
    busy: Backup.running
    outcome: Backup.failed ? NeuralCard.Outcome.Failed
        : Backup.pending > 0 ? NeuralCard.Outcome.Found : NeuralCard.Outcome.Settled
    target: apply

    ColumnLayout {
        id: content
        x: 24
        y: 24
        width: parent.width - 48

        NeuralPill { icon: "history"; label: Backup.lastRun }
        RowLayout {
            spacing: 8
            NeuralButton {
                id: apply
                tone: NeuralButton.Tone.Primary
                emphasized: card.found
                mainText: Translation.tr("Apply")
                onClicked: Backup.apply()
            }
            NeuralButton {
                mainText: Translation.tr("Scan")
                materialIcon: "refresh"
                iconMotion: NeuralButton.IconMotion.Turn
                busy: Backup.running
                onClicked: Backup.scan()
            }
        }
    }
}
```

### NeuralButton

| Member | Meaning |
| --- | --- |
| `mainText`, `materialIcon` | Both optional. An icon-only button needs its own `Accessible.name`. |
| `tone` | `Tonal` (default), `Primary` for the one main action, `Danger` |
| `iconMotion` | `Still` (default), `Lean` for links, `Lift` on hover, `Turn` when `busy` starts |
| `busy` | Light circles the outline. Also disables the button, unless you bind `enabled` yourself. |
| `emphasized` | Stronger resting arcs. Use it on one button at a time. |
| `glow()`, `sweep()` | One soft glow, or one turn of light |
| `lights`, `lightIndex` | Resting arcs. Buttons in a group take turns through four presets in declaration order. |
| `colBackground`, `colText`, `colLight`, `minimumWidth` | Overrides for a tone |

It is a `RippleButton`, so `toggled`, `altAction` and tooltips work as usual,
but `toggled` has no lit style of its own yet.

### NeuralCard

| Member | Meaning |
| --- | --- |
| `busy` | A task is running |
| `outcome` | `Settled`, `Found` or `Failed`. Read when `busy` clears, so set it no later than that. |
| `target` | The button a `Found` light travels to and makes glow |
| `found`, `failed` | What the light currently shows. Prefer these over your own state for styling. |
| `interactive`, `clicked()`, `accessibleName` | Make the background a button. It ignores clicks while busy. |
| `sweep()`, `sweeping`, `sweepFinished()` | One turn for a handoff. The signal always follows, at once without motion. |
| `sideFade` | Free space beside the card, see [section 6](#6-diagnose-a-clipped-glow) |
| `colSurface`, `colLight`, `colDots`, `radius` | Appearance overrides |

The card has no padding or implicit height. Children paint above the light.
If an interactive card holds a button that can be disabled, a click on that
disabled button reaches the background.

### NeuralGroup

Wrap a layout in it, with the layout's implicit size. Buttons find the nearest
group by walking up their parents when they are created, at any depth and
inside a `Repeater`. A button moved to another parent later keeps its group.

### Surface inputs

Only needed when building a new control on `NeuralSurface` directly. The rest
of this guide explains how the components above work.

All geometric lengths use QML logical pixels. The shader host sizes itself
relative to its parent. Size the parent through the layout.

| Input | Meaning |
| --- | --- |
| `radius`, `surface`, `accent`, `ink` | Required corner radius and three theme colors. Use solid roles because the shader computes coverage itself. |
| `isButton` | Real value 0 for the card path, 1 for the control path. The default paint margins are 22 and 12 pixels respectively. |
| `diffusion` | Multiplier for softness at lit button arcs. The default is 1. The bar visualizer uses 1.9 for a deeper inward fade and a soft outer glow inside the same paint margin. |
| `sideFade` | Available horizontal space outside the control. Defaults to its paint margin. Pass the actual gutter on a page. |
| `lights` | Two normalized button light centers packed as `(x1, y1, x2, y2)`. The origin is the top left. |
| `pointer` | Local pointer in the unexpanded parent. The default is the center. |
| `heat` | Animated interaction intensity. Zero at rest. Keep normal button values within 0 to 1. |
| `follow` | Animated travel of a button's two arcs, from `lights` at 0 to `pointer` at 1. Set it from pointer hover only, so keyboard focus brightens the arcs in place. |
| `flash` | One press envelope, 1 to 0. The host starts it on press. |
| `phase`, `strength` | Travel in turns and visibility of the moving edge light. A strength of zero skips its path and shader work. |
| `phase2`, `strength2` | A second traveling light on the same path. `cornerPhase()` and `sidePhase()` return useful targets. |
| `vigor` | Card only. 1 is the full resting light, 0 dims the washes and shrinks the dots. |
| `emphasis` | Button only. Raises the resting arcs of one action, 0 to 1. |
| `door` | Button only. Local edge point where light crosses to or from a neighbor, plus 1 when it does. Change it only while `follow` is close to 0 or 1. |
| `ripple(x, y)`, `waveDuration` | Sends one ring of larger dots out from a local point. Does nothing with reduced motion. |
| `margin` | Paint space on each side. A compact host can set it to the available positive inset, as the [bar visualizer](../../modules/ii/bar/widgets/audioVisualizer/NeuralAudioVisualizer.qml) does with 4 pixels. |
| `extent`, `orbit` | Derived by the host. The last vector carries the edge point in local pixels and its strength. |

Use the inherited `visible` result to select the fallback. The host hides on
the Qt Quick software backend and when the shader reports an error. A solid
fill, meaningful label and focus feedback must work in either case.

## 4. Paint the blur and the dots

Read the fragment shader from `main()` outward. Each surface paints one
expanded quad. It constructs a soft edge mathematically, without sampling
the desktop, a screenshot, the logo or the children of the control. This
keeps the text crisp, even during a press.

### Local coordinates and the signed distance

`extent` includes the extra margin on all four sides. Recover the logical
size and position first. A negative distance is inside the rounded rectangle,
zero sits on its edge, and a positive value is outside.

```glsl
vec2 size = max(extent - 2.0 * margin, vec2(1.0));
vec2 p = qt_TexCoord0 * extent - margin;
float r = min(radius, min(size.x, size.y) * 0.5);
vec2 d = abs(p - size * 0.5) - size * 0.5 + r;
float edge = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - r;
```

The visible edge and the pointer now share a coordinate system. Changing the
paint margin will leave the origin of the button in place. Use the same
effective radius as the ripple, including while pressed. This implementation
assumes one radius for all four corners. A grouped button with independently
animated corners needs a corresponding distance function and path.

### Local diffusion

1. Define a light field as `exp(-dot(offset, offset))`. Divide the offset by
   a two-dimensional span before evaluating it. A larger horizontal span
   spreads the light sideways.
2. On the card, compute offsets from the bottom left and bottom right. The
   reference span is a quarter of the width capped at 240, and 48% of the
   height capped at 150. The right pool is slightly inset and lifted. Keep
   both connected to an edge across layout changes.
3. Use the stronger local field for coverage. Begin with a 0.65 pixel
   transition and add `max(20 * sweep, 62 * tip)` on the card. This gives
   the right side a much softer transition. Those numbers govern inward
   softness. Actual paint outside the shape has a smaller budget.
4. Compute coverage as `1 - smoothstep(-blur, min(blur, margin), edge)`.
   Changing the width of this transition only where the field is strong
   leaves the opposite edge well defined.
5. Add a halo only through the remaining transparency. The final output is
   premultiplied. Multiply both color and alpha by the side fade and
   `qt_Opacity`. Limiting halo to one prevents hot pixels on a simultaneous
   hover and press.

If a shape looks like a bright rectangle floating in empty space, first move
its center toward the boundary. If the entire control looks out of focus,
reduce the field span or its weight in the blur calculation. Increasing a
global blur will also weaken the button's silhouette.

### Halftone construction

The shader repeats a small square cell. Offset alternate rows by half a cell
to get a staggered pattern. Measure the distance from the center of the cell,
then vary the radius continuously with a separate field.

```glsl
p.x += mod(floor(p.y / pitch), 2.0) * pitch * 0.5;
float d = length(mod(p, pitch) - 0.5 * pitch);
float r = pitch * 0.255 * amount;
float dotMask = (1.0 - smoothstep(r - 0.55, r + 0.55, d))
              * smoothstep(0.04, 0.42, amount);
```

| Setting | Card | Button |
| --- | --- | --- |
| Pitch in logical pixels | 5.6 | 3.7 |
| Maximum geometric dot radius | About 1.43 | About 0.94 |
| Resting field | Two smaller patches inside the lower washes | Pair of localized arcs |
| Protection for content | Small field near text | Edge mask fades between 21 and 8 pixels inside the button |

The final smoothstep suppresses faint pinpricks near zero. Tune pitch to
change density, the radius factor to change dot size, and the field to
change coverage. Avoid adjusting all three at once. At fractional scale,
inspect both the static texture and its motion. A dense, equally bright
grid often shimmers. Reduce its footprint and contrast before making the
dots larger.

### Button light placement

Use `lights` to choose the two centers of the resting texture. The shader
takes the stronger of the two contributions. Close centers therefore give a
single broad patch instead of a double-bright overlap.

| Action | First center | Second center | Visual effect |
| --- | --- | --- | --- |
| Update | 0.07, 0.14 | 0.86, 0.94 | Opposite corners frame the large label |
| Check now | 0.06, 0.20 | 0.35, 1.00 | A left wash curls under the icon |
| GitHub | 0.56, 0.02 | 0.93, 0.19 | Light catches the upper edge |
| Optional features | 0.94, 0.80 | 0.98, 0.57 | Light gathers at the trailing end |

Choose placements while viewing the entire row. A repeating diagonal across
every button quickly looks stamped. Preserve the label's solid core when
the buttons stack or stretch.

## 5. Connect pointer, keyboard and task state

### Pointer movement

Track the pointer on the control with a passive `HoverHandler`. The shader
extends beyond the hit target, so tracking on the shader would move the
origin and activate the effect in the gaps. Keep the handler separate from
the button's own press recognizer. Use `onClicked` for the action.

1. While hovered, copy `tracking.point.position` into a stored point and
   animate it with `PropertyAnimation`, `elementMoveSnap` and `OutCubic`.
   The default chase lasts 150 ms. Hold the last point on exit. Skip the
   animation for the first point of a fresh hover, while `follow` is zero.
2. Pass the smoothed point to the surface. Animate `heat` independently via
   `elementMoveFast`. The reference uses 0 at rest, 0.65 on hover or visual
   focus and 1 while down.
3. Move the light the button already has. `follow` slides both resting arcs
   to the pointer over `elementMoveEnter`, and the second arc trails the
   first through `follow * follow`. Each arc mostly keeps its own height,
   so the light runs along the edge and leaves the label clear. Never add
   a separate spot under the pointer: the button would then show two glows.
   The dot grid itself shifts by only 15% of the pointer displacement.
   The card follows the same rule. Its own pointer light fades out while
   an action is hovered, handing the light over to that button.
4. On the rising edge of `down`, restart a single 1 → 0 flash with
   `elementMoveEnter` and `OutQuad`. It expands the arcs, widens the soft
   edge and briefly lights the outside of the control, mostly beside
   the arcs. A canceled press can show feedback without invoking the action.
5. Keep the shader at `z: -2` behind the native ripple and label. Make the
   normal fill transparent only while the shader is available. Do not put
   another full-size input handler over the button.

For keyboard navigation use `visualFocus` and the native button activation
path. For touch, pressure and ripple still work without a moving pointer.
With `Appearance.reducedMotion`, disable tracking animations, the burst,
the orbit and the animated loading indicator. Keep status text, focus and
static state colors available.

### Pass the light between neighbors

When the pointer leaves an action toward another one, the arcs exit through
the facing edge and enter the next button at the same place. `passLight()`
sets both doors one tick after the hover change, when the card has the new
pointer position. The resting arcs of each button fade while its light is
away, so there is still one glow per button. On a pass too quick to finish,
the arcs keep the door they already had.

A press also sends a ring of dots out from the pointer. Inside a button it
stays faint behind the label. Icons move only as a reply: the GitHub arrow
leans on hover and the Optional features piece lifts out and clicks back in.
Choose one with `iconMotion`. It never affects layout.

### Make the light travel along a rounded rectangle

A rotating point on a circle would leave the boundary of a wide card.
`NeuralSurface.edgeLight()` measures distance along the actual outline.
The calculation happens once per active surface per frame in QML. The
shader receives a single `vec3` with x, y and intensity.

- Begin on the left edge, just above the bottom-left curve. Travel upwards,
  round the top-left corner, cross the top, then round the top-right corner.
- The first half has length `(h - 2r) + (w - 2r) + πr`. Each quarter arc
  consumes `πr / 2`. On an arc, divide local travel by `r` for the angle.
- Rotate the first half by 180 degrees for the second half, using
  `(w - x, h - y)`. A whole turn lands exactly at the starting point.
  Linear phase gives uniform speed through the corners.
- Each surface resolves the same normalized phase against its own size.
  The button and card arrive at the same stage together. No layout property
  or label rotates.
- The shader builds a pool around this point, then attenuates it with
  `exp(-abs(edge) / depth)`. Depth is 11 for buttons and 36 for the card.
  The pool lights a small patch of dots. Near the top of the card, only
  the inward light remains so the scroll boundary stays clean.

### Let the service own the duration

**Check now.** Both the background and the check button call
`ShellUpdates.refresh()`. The service sets `checking` before reading state,
then clears it when the check ends or its watchdog fires. Disable both check
targets during that period. A check started elsewhere can drive the same UI.

Bind strength to `checking` and animate it in with `elementMoveFast`. The
linear phase takes six enter durations per turn, about 2.4 seconds at the
default speed. Leave the resting corner fields in place throughout. The
refresh icon makes one turn as the check starts.

When the check ends, the light shows what it found. `land()` runs one pass of
three enter durations and then every clock stops.

| Result | Ending |
| --- | --- |
| Up to date | The light splits. Each half follows the outline to one bottom corner and fades into its wash. |
| Update found | Both halves meet beside Update, which glows once and keeps stronger arcs through `emphasis`. |
| Remote unreachable | The light stays whole, coasts a little and dies out. `vigor` falls to 0 and stays there until the next check. |

Read the result only after `checking` clears. The service fills in
`remoteCommit` earlier, while the check is still running. A new check during
the ending picks up from the current position. If the page opens with an update
already known, Update glows once after the page transition. It never pulses.

**Update.** The service launches the installer in a detached terminal.
Confirmation, output and installation continue there, even across a shell
restart. There is no completion signal for that process in the card.

- Emit `updateRequested` immediately. Start a single eased turn on the card
  and primary button, with strength `sin(π * phase)`. Disable the action grid
  and the background shortcut together. Otherwise a second click on the
  disabled Update button can fall through and start a check.
- Emit `updateFeedbackFinished` after the enter duration. The page closes
  Settings at that point. With reduced motion or a missing shader, emit it
  immediately after requesting the launch.
- Keep installation success and failure out of this animation. It acknowledges
  the handoff only. If a new action has a real completion signal, follow the
  check pattern instead.

Continuous movement is reserved for an active task and its short fade.
There is no clock ticking at rest. Keep buttons that just navigate or open
a URL on press feedback alone.

## 6. Diagnose a clipped glow

The update card originally lost its side glow exactly at the left and right
edges of the page. The shader already painted outside the rounded rectangle.
Two ancestors discarded those pixels before composition.

Trace the scene from the inside out. Each step must be wide enough for the
previous step's output.

```text
SettingsWindow.contentViewport      page width + 2g, vertical clip retained
└── pageLoader                      x = g, width = page width
    └── AboutConfig / ContentPage   normal layout width
        └── StyledFlickable         left and right margins = −g
            └── contentColumn       left and right margins = +g
                └── UpdateHero      normal width and normal hit area
                    └── NeuralSurface   22 extra paint pixels on each side
```

Here `g` is the space available on each side. It is 8 logical pixels in the
default Settings layout. With an 846-wide page, the viewport and flickable
are 862 wide while the loader, column and card stay 846 wide.

1. The page opts in with `horizontalBleed` using the Settings controller's
   content padding. Forward the same amount to `ContentPage.horizontalBleed`
   and `UpdateHero.sideFade`. A page without this opt-in keeps its geometry.
2. The outer viewport caps the request at the actual padding. Negative
   layout margins expand its bounds and its rounded mask. Offset the loader
   by the same amount and subtract twice that amount from its width.
3. Expand the inner flickable horizontally and compensate on the content
   column. Its fade texture now covers the gutters too. Preserve the
   vertical clip so the list cannot paint over the search field.
4. Set the card's `sideFade` to the available gutter. Evaluate the horizontal
   distance outside the logical card as `max(-p.x, p.x - size.x)`. Fade to
   transparent by the end of the gutter. The lower edge still has the full
   paint margin.
5. Check the top of the page, scroll partway down, then repeat with scroll
   fades off and with an opaque window. The scroll fade, the window mask and
   the corner cutouts take different paths.

A layer creates its own texture boundary. Setting `clip: false` on the card
cannot recover pixels outside an ancestor's texture. Raising `z` only
changes draw order. If a new host has no space, allocate space inside that
host or keep the effect inward. Do not expand the pointer target into a
neighboring control, turn off all page masks or change global content padding
to fix a single card.

## 7. Build and verify the shader

The runtime loads the compiled Qt shader package through a URL relative to
`NeuralSurface.qml`. Run the following from the ii configuration root with
Qt 6 Shader Tools available. On this development system the binary is
`/usr/lib64/qt6/bin/qsb`.

```sh
cd modules/common/widgets/shaders
qsb --qt6 --qsbversion 64 -o neural.frag.qsb neural.frag
qsb --dump neural.frag.qsb
```

Keep the source and compiled package together in a change. A QML-only
adjustment to a property value needs no rebuild. Every GLSL change does.
Check these details when extending the effect.

- Keep `qt_Matrix` and `qt_Opacity` first in the standard binding-zero
  uniform block. Respect `std140` alignment. Let the compiler generate the
  reflection data.
- Match each custom uniform's spelling and type to its QML property.
  Examples include `real` for a float, `vector2d` for `vec2`, `vector3d` for
  `vec3`, and `color` or `vector4d` for `vec4`.
- Keep the local math in logical pixels. Scaling pitch separately by device
  pixel ratio will change its size relative to the labels.
- Keep the expensive path conditional. Compute the edge point in QML when
  active, then evaluate only its local contribution per pixel. Avoid a
  texture per dot, a QML repeater for the pattern or a full-page blur pass.
- Check runtime shader status as well as QML compilation. A compiled page
  can still be using a fallback because its shader resource is missing.

## 8. Validation for contributors and agents

Start with a small Qt Quick fixture in an isolated rendering environment.
Use the real widget and a mock service. Stub `refresh()` to record calls and
drive `checking` explicitly. Record `updateRequested` and
`updateFeedbackFinished` instead of connecting them to a real updater.
Use Qt Test pointer events and render only the fixture item with
`grabToImage()`. This workflow needs no running-shell IPC, desktop capture,
shell restart, network probe or installation.

First test the component by itself. Then mount it in a width-constrained
layout with the actual scroll clip, mask, heading and banner. An isolated
card alone cannot reproduce the original side clipping.

| Test | Expected result |
| --- | --- |
| Rest, light and dark themes | Distinct filled actions, quiet center, soft lower corners and locally varying dots |
| Move across every button and leave | The resting arcs travel to the pointer and leave their corners dark, with one glow per button. Each action returns to its own arcs |
| Press, drag out and release | Feedback can appear, no unintended click or background action |
| Keyboard focus and activation | Visible focus, meaningful accessible name, one activation |
| Check via button and via background | Each starts one check. A second check during the first is ignored. |
| Check longer than one turn | Continuous edge travel through the corners, stationary labels and readable busy state |
| Success, failure, timeout and a very short check | Each ends as described for its result, then strength is zero and every clock stops |
| New check during the ending | The light builds again from where it was |
| Automatic check during a test | Disable `update.autoCheckInterval` in the fixture. A real check would cut the ending short. |
| Update, then immediately click it again | One launch request, one feedback completion, no extra launch or background check |
| Reduced motion | No orbit, animated chase or launch wait. State labels still change. |
| Shader unavailable | Solid, legible and operable controls with no dependency on an animation callback |
| Widths around 496, 720 and 846, plus a wide window | Logo clears the status and actions. Long branches move or elide. Three and four actions fit. |
| English and Portuguese, long translations, fractional scale | No cropped labels, oversize dots, shimmering patches or tooltip wider than its limit |
| Scroll, opaque and translucent windows, performance mode | Side fades finish in the gutters. Content never passes over the search field. |
| Promotion disabled | Both the heading and the artwork disappear together |

For a geometry regression test, sample `edgeLight(i / 512)` for all integers
from 0 through 512. Verify the first and last points match, every point lies
within the logical rectangle, and each step is at most the perimeter divided
by 512 plus a small floating-point tolerance. Include zero radius and a
capsule with radius half the short side. For timing tests use the current
animation tokens and allow for a rendered frame. Do not assume 60 Hz.

### Troubleshooting

| Symptom | Check first |
| --- | --- |
| Hard vertical cut through a pool | Compare shader extent, available gutter, flickable width and outer layer width |
| Uniform dotted wallpaper | Inspect the field driving dot radius separately from the light field |
| Text becomes hazy | Confirm that labels are siblings above the shader and that the dot mask fades before the label |
| Hover lights jump on entry | Read coordinates from the unexpanded control, then smooth one point |
| Motion jumps at the loop boundary | Compare phases 0 and 1 and inspect both half-turn joins |
| Idle CPU or GPU activity | Check the loop's running condition and the actual value of strength after the exit animation |
| Press skips straight to a closed window | Check the order of the request and feedback signals and the reduced-motion path |
| Color changes seem to have no effect | Inspect the selected palette roles, shader status and compiled package path |
| Layout grows when glow is enabled | Keep paint margins out of implicit width and compensate both sides of the viewport |

### Before handing off a change

- [ ] Identify the host, the primary action, the secondary actions and the
      real state that justifies motion.
- [ ] Reuse the `Neural*` components before building on `NeuralSurface`. Keep application
      logic outside the paint component.
- [ ] Check the resting design in both themes before adjusting motion.
- [ ] Test long labels, narrow layouts, the solid fallback and reduced motion.
- [ ] Rebuild the package after shader edits and inspect the actual rendered
      component inside its clipping ancestors.
- [ ] Report which states were simulated and which operations were exercised.
      A simulated launch does not establish that an update succeeded.
