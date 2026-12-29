# Desktop surface - the bottom-layer window and its input mask

The shelf is drawn on a layer-shell surface on the bottom layer, not in a window, so windows cover it and it never takes the keyboard. Only its controls and covers take the pointer; everything else clicks through.

## How it works

- `shell/DesktopLayer.qml:window` is a `PanelWindow` anchored to all four edges of the output, namespace `gamesnack`, exclusive zone 0 (stays clear of bars). The other namespaces are `gamesnack-keys` (keyboard, see [navigation mode](../input/navigation-mode.md)) and `gamesnack-handle` (see [put away](put-away.md)). Table: [layer.md, Surfaces](../../../docs/layer.md#surfaces).
- *Why:* a layer surface rather than a window, so GameSnack never shows up as a window in bars.
- `shell/shell.qml:targetScreens` holds the configured output only, and is empty until settings, state and the design are ready (`shell/shell.qml:lookReady`). *Why:* the first frame must be the right one. It is also empty while that output is missing: do not fall back to another one.
- Do not give this surface any `keyboardFocus` but `None`, because a click on a card would then take the keyboard from the window the user is typing in.
- Input mask: one `Region` per entry of `shell/Shelf.qml:hitItems`, built by `shell/Shelf.qml:collectHitItems`. With the settings page open the mask is the page's panel alone. While `slide > 0` or put away it is empty.
- **The mask trap:** a `Region` follows only its item's own `x`, `y`, `width`, `height`, not those of parents, and not `scale`. So every hit item must be a direct child of an item at the window origin (`Shelf`, or `CategoryBar`, which fills it), and is moved and resized, never transformed. Do not wrap a control in a positioned `Item` or move an ancestor of one, because the click area stays behind.
- Regions sit at the target geometry at once; only the drawing follows with an animation (`shell/Card.qml:drawX`).
- A new control needs: a place in `collectHitItems` (in `shell/ui/CategoryBar.qml:collect` for one in the category row), a call of it on `onVisibleChanged`, and press behaviour as in [controls](controls.md).
- A moved pointer (not events at a resting one) sets `shell/Session.qml:padActive` to false, which switches the hints back from pad to keys.
- With `GAMESNACK_DEBUG=1`, IPC target `gamesnack-debug` reports where everything is (`shell/Shelf.qml:report`); the tests aim the pointer from it.

Tests: `tests/shell/layer.test.sh`, `tests/shell/pointer.test.sh`, `tests/shell/pointer-modern.test.sh`.

## Related links

- [Controls](controls.md)
- [Layout and covers](layout-and-covers.md)
- [Put away](put-away.md)
- [Navigation mode](../input/navigation-mode.md)
- [layer.md: Do not change carelessly](../../../docs/layer.md#do-not-change-carelessly), [Behaviour to know about](../../../docs/layer.md#behaviour-to-know-about)
