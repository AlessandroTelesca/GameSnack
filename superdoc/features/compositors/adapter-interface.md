# Compositor adapter interface - what GameSnack needs of a compositor

All compositor-specific behaviour of the shell sits behind `shell/compositor/Adapter.qml`. These are compositor adapters, not launcher adapters.

## How it works

- `shell/compositor/Compositor.qml:adapter` creates one of [niri](niri.md), [Mango](mango.md), [Hyprland](hyprland.md) or `Generic.qml`, once, at start.
- `Generic.qml` knows nothing: no automatic mode, no gamepad; the mouse, launches and `gamesnack nav` work as far as the compositor gives a new bottom-layer surface the keyboard.
- The member list and the steps for a new adapter are the head comment of `Adapter.qml`. In short:

| Member | Means |
| --- | --- |
| `connected` | state is current; while false all of it is empty, and there is no automatic mode or gamepad |
| `focusedOutput`, `focusedWindowId`, `isEmpty` | focused output; window with the keyboard or null; output's workspace has no window |
| `windowOpened`, `windowClosed`, `windowActivated`, `workspaceFocused` | events |
| `tool`, `focusedOutputCommand`, `parseFocusedOutput`, `focusOutputCommand` | used by [navigation mode](../input/navigation-mode.md); empty command = cannot |
| `automaticSupported`, `autoFocus` | [automatic mode](../input/automatic-mode.md) and its keyboard interactivity |
| `keysHeld` | set by the shell: the key surface has the keys |
| `keysComeBack`, `focusMayHaveMoved`, `layersCommand`, `parseLayers` | for a compositor that does not give keys back, used by `shell/KeyReturn.qml` |

- The head comment does not list everything: a new compositor also needs a `ConditionEnvironment=|...` line in `systemd/gamesnack.service.in` (else the service is skipped there) and its name in `install.sh` (`installed_for` and the messages of `install` and `remove`); see `tests/install/compositors.test.sh`.
- An adapter's long-running processes need `setpriv --pdeathsig`, as they inherit the lock of `gamesnack run`; log an outage once.
- The choice is made **twice**, in `shell/compositor/Choice.js:compositor` and `backend/lib/compositor.sh:compositor`. Change both, and the rows in `tests/compositor/choice.test.sh`, which holds them together.
- Order: `GAMESNACK_COMPOSITOR`; niri if `NIRI_SOCKET` belongs to this `WAYLAND_DISPLAY` (a niri nested in another session); `XDG_CURRENT_DESKTOP`; `MANGO_INSTANCE_SIGNATURE`; `HYPRLAND_INSTANCE_SIGNATURE`; a `NIRI_SOCKET` that is not another display's; else `other`.
- Hotkeys are not part of this: `backend/hotkeys.sh`, see [hotkeys](../settings/hotkeys.md).

Tests: `tests/compositor/choice.test.sh`, `tests/shell/generic.test.sh`.

## Using it

Nothing to set. `GAMESNACK_COMPOSITOR` forces `niri`, `mango`, `hyprland` or `other`. What works where: [Compositors](../../../docs/install.md#compositors).

## Related links

- [niri](niri.md), [Mango](mango.md), [Hyprland](hyprland.md)
- [Navigation mode](../input/navigation-mode.md), [Automatic mode](../input/automatic-mode.md), [Gamepad](../input/gamepad.md)
- [Compositors](../../../docs/layer.md#compositors)
