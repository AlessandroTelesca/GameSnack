# Put away - slide GameSnack off the screen, keep a handle

"Put away" means all of GameSnack is gone to the right and only a thin grey bar is left, which brings it back. It is not the same as a game the user hid, see [categories and search](categories-and-search.md).

## How it works

- The flag is `putAway` in [state.json](user-state.md): `shell/UserState.qml:putAway`, exposed as `shell/Session.qml:putAway`. It survives restarts and crashes.
- **Naming trap:** IPC `hideShelf`/`showShelf`/`toggleShelf`, CLI `hide` and the `hidden` field of `gamesnack status` all mean put away. `hidden` in `state.json` is a list of game ids.
- `shell/Session.qml:onPutAwayChanged` closes navigation mode, the settings page, search and details, however the flag changed (also by an edit of the file).
- `shell/shell.qml:putAway` (the command) first ends navigation mode with the reason `command`, so focus goes back where `nav` fetched it from. The arrow calls `setPutAway` directly and leaves focus where it is.
- The slide is `shell/shell.qml:slide` (0 in place, 1 away), driven by the `shell/shell.qml:mover` `FrameAnimation` against `Date.now()`, over `shell/ui/Theme.qml:fade` (280 ms, 0 with `animations` off). Do not replace it with a Qt animation or timer, because those run ahead while a new surface draws its first frames. A clock set back ends the slide at once.
- On the way back the slide waits until the new surface has drawn (`shell/shell.qml:arriving`, signal `drawn`), with a 500 ms fallback.
- `shell/Handle.qml` is mapped as soon as the flag is set, while the shelf is still on its way out; the shelf surface is destroyed once it is fully out (`shell/shell.qml:surfaced`). While put away there is no key surface, navigation mode or pad helper (`shell/Controller.qml:gate`). Scans and art fetching go on.
- The handle is a surface of its own, no larger than what takes the click. Its click is `Qt.callLater`'d, because it destroys the handle; so is the arrow's (`shell/Shelf.qml:stow`).
- The `Could not start` message keeps; its timer does not run while put away.

Tests: `tests/shell/hide.test.sh`.

## Using it

The arrow beside the gear, or `gamesnack hide`, `show`, `toggle` (`toggle` also as a [hotkey](../settings/hotkeys.md)). Click the bar to return. `nav on`, `nav toggle` and `settings` bring it back first; `nav off` does not. See [usage.md](../../../docs/usage.md#putting-it-away).

## Related links

- [CLI](../operations/cli.md)
- [User state](user-state.md)
- [Desktop surface](desktop-surface.md)
- [Automatic mode](../input/automatic-mode.md)
- [layer.md: Put away](../../../docs/layer.md#put-away) (bar geometry and the full list of effects)
