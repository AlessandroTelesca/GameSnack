# Styling Guide

Rules for anyone writing UI here. Tokens live in `shell/ui/Theme.qml` (what is in effect) and `shell/ui/Design.qml` (what a design may change); shared controls are in `shell/ui/`. The top rule: **take colours, fonts, weights and radii from `Theme`, never a literal at the call site; pass text sizes through `Theme.style.type()` and derive other sizes from the window (`unit`) or the text size, not from fixed pixels**, so that all three [designs](../features/designs/design-system.md) keep working.

## Colours, type, shapes

`Theme` repeats the common colours and weights; the rest is `Theme.style.<name>`.

An example for `shell/Shelf.qml`:

```qml
Rectangle {
    width: label.implicitWidth + 2 * label.font.pixelSize
    height: Theme.style.chipHeight(label.font.pixelSize)
    color: Theme.panel
    border.width: 1
    border.color: Theme.edge
    radius: Theme.style.radius("pill", height, label.font.pixelSize)

    Text {
        id: label
        anchors.centerIn: parent
        text: "Label"
        textFormat: Text.PlainText
        color: Theme.textDim
        opacity: Theme.style.soften(0.8)
        font.family: Theme.font
        font.pixelSize: Theme.style.type(Math.max(12, Math.round(unit * 0.0165)), 14, unit)
        font.weight: Theme.medium
    }
}
```

`unit` is the shorter side of the window (`Shelf.unit`).

- Do NOT write `"#..."` or a fixed radius; add a property to `Design.qml` if no token fits, so each design can set it.
- Do NOT give a `Text` another format than `Text.PlainText`: every one in `shell/` sets it, and titles come from outside.
- Do NOT fade dimmed text with a bare `opacity`; use `Theme.style.soften()`, because `dms` and `modern` set `dimming: 0`.
- Do NOT tell something by colour alone; add a sign or weight ([settings page](../../docs/layer.md#the-settings-page)).
- Do NOT use `Theme` inside a design file.

Where the code itself breaks the literal rule: fixed black and white overlays on art in `shell/ui/WideCover.qml`, `shell/ui/Frost.qml`, `shell/ui/Light.qml` (white mixed into the accent) and the "Starting" shade of `shell/Card.qml`; a black gradient in `shell/ui/Hero.qml`; a radius computed by hand for the facts pane in `shell/ui/InfoPanel.qml`, and plain `height / 2` or `width / 2` round ends on small marks (tab line in `shell/ui/Chip.qml`, scroll line in `shell/Shelf.qml`, favorite badge in `shell/Card.qml`, `shell/Handle.qml`, scroll marker in `shell/ui/SettingsPage.qml`). `shell/ui/SettingsRow.qml` fades disabled rows with a bare `opacity`. Do not copy these into controls.

## Controls

Every control takes the pointer through `shell/ui/Press.qml`. *Why:* in navigation mode a press takes the keyboard from GameSnack and Qt then cancels the click, so the control has to act on the press ([details](../../docs/layer.md#a-click-on-a-control-during-navigation-mode)).

In `shell/Shelf.qml` (`shelf` is its root):

```qml
Chip {
    role: "button"
    textSize: shelf.barText
    text: "Undo"
    activateOnPress: shelf.session.navActive
    onTouched: shelf.session.keysTaken()
    onActivated: shelf.session.undoHide()
}
```

- `activateOnPress` follows navigation mode on the shelf; on the settings page it is `true`.
- Emit `Session.keysTaken()` from `onTouched`, or one click ends navigation mode. Where the action may end the mode itself (play, a cover) `Shelf.activate` emits it only if nothing started.
- Do NOT use a bare `MouseArea` with `onClicked` for a control. The exceptions in the code: `shell/Card.qml` (own press handling, with hover), the slider of `shell/ui/SettingsRow.qml` (a drag), `shell/Handle.qml` (its surface takes no keyboard) and a wheel-only area in `shell/ui/SettingsPage.qml`.

### The shared parts

| Part | Use | Set |
| --- | --- | --- |
| `Chip.qml` | every small button | `role` (`button`, `icon`, `chip`, `segment`, `tab`), `icon`, `text`, `note`, `textSize`, `marked` (current one), `filled` (current with focus), `ringed: false` inside a row |
| `CloseButton.qml` | anything that closes or dismisses | `sign`, width and height. *Why:* one sign which looks and measures the same everywhere |
| `Icon.qml` | drawn signs | `name` (list in the file), `size`, `color`. *Why:* no font has them all. Add a new sign as a `Shape` there |
| `Decor.qml` | hover, press and focus layer, and the button outline, on a new control | `radius`, `ink`, `hovered`, `pressed`, `focused`, and `ringed: true` for a button (without it `modern` shows nothing) |
| `Pane.qml` + `SettingsRow.qml` | every settings row | describe the row, do not draw it |

As in `shell/ui/Details.qml` (`panel` is its root):

```qml
CloseButton {
    id: cross
    x: parent.width - width - Math.round(panel.padding * 0.4)
    y: Math.round(panel.padding * 0.4)
    width: Math.round(panel.textSize * 2)
    height: width
    sign: panel.closeSize
    activateOnPress: panel.activateOnPress
    onTouched: panel.touched()
    onActivated: panel.closed()
}
```

A settings row is data returned by a pane's `row(id)`, with the id listed in `ids`. The kinds are at the top of `shell/ui/Pane.qml`; see [the settings page](../features/settings/settings-page.md). From `row(id)` in `shell/ui/PaneDisplay.qml`:

```qml
case "animations": {
    const on = page.value("animations");
    return {
        kind: "switch", label: "Animations", on: on, enabled: prefs.writable,
        set: next => page.put("animations", next),
        reset: on !== prefs.defaults.animations ? () => page.restore("animations") : undefined
    };
}
```

## Hit items and the input mask

The surface takes input only inside `shelf.hitItems` (or the settings panel). A `Region` follows its item's own `x`, `y`, width and height, not those of parents or transforms.

- A hit item is a direct child of `Shelf` (or of `CategoryBar`, which fills the window), positioned by its own `x` and `y`, and added in `Shelf.collectHitItems` (a child of `CategoryBar` in `CategoryBar.collect` instead).

```qml
// in shell/Shelf.qml, after the "i" button (more)
Chip {
    id: extra
    visible: play.visible
    x: more.x + more.width + Math.round(play.textSize * 0.6)
    y: play.y
    textSize: play.textSize
    text: "Extra"
    activateOnPress: shelf.session.navActive
    onTouched: shelf.session.keysTaken()
    onActivated: { /* what it does */ }
    onVisibleChanged: Qt.callLater(shelf.collectHitItems)
}
// and in collectHitItems(): if (extra.visible) items.push(extra);
```

- Do NOT nest it in a positioned parent, and do NOT `scale`, rotate or translate it: the mask stays where the item was. Transform a child instead, as `Card.qml` turns its `face`.

See [desktop surface](../features/shelf/desktop-surface.md).

## Nothing draws at rest

With nothing happening, no frame is drawn ([why it matters](../../docs/layer.md#at-rest)).

- Do NOT add looping or repeating animations, blinking or spinners. The caret does not blink and "Starting…" stands still.
- Durations come from `Theme.move` (a step) and `Theme.fade`, which are 0 with `animations` off. The accent change and the light of `modern` have their own, and check `animations` themselves.
- Build an effect only while it runs.

The `Behavior` works on any item. The `Loader` is from `shell/ui/Light.qml`, where `run` is its animation and `glow` a `Component`.

```qml
Behavior on opacity { NumberAnimation { duration: Theme.fade } }

Loader {
    anchors.fill: parent
    active: run.running && light.way === "glow"
    opacity: light.level
    sourceComponent: glow
}
```

- Do NOT switch a QML layer off and on again out of sight: it stays empty (see [art and logos](../features/shelf/art-and-logos.md)).

## Panels

A panel which may be `frost` draws `Frost` first, and is transparent itself then. Over the shelf, set `solid`.

As in `shell/ui/Toast.qml`:

```qml
Rectangle {
    id: toast
    property int textSize
    color: Theme.style.frost ? "transparent" : Theme.panel
    radius: Theme.style.radius("pill", height, textSize)

    Frost {
        radius: toast.radius
        tint: Theme.panel
        solid: true
    }
}
```
