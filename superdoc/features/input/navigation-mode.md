# Navigation mode - keyboard control from the bottom layer

GameSnack has no keyboard focus at rest. Navigation mode maps a second, 1x1 layer surface that holds the keyboard, so the shelf can be driven by keys and the search field can be typed into.

## How it works

- The key surface is `shell/KeyGrabber.qml` (namespace `gamesnack-keys`, empty input mask), created by `shell/shell.qml:grabbers` only while `shell/Session.qml:navActive`. *Why a surface of its own:* niri grants on-demand focus on mapping, not on a change of interactivity, and remapping the cards makes them blink ([What was tried](../../../docs/layer.md#what-was-tried), commit `ea652fb`).
- Do not give the visible surface any `keyboardFocus` but `None` (`shell/DesktopLayer.qml`), because a click on a card would then take the keyboard from the window the user types in.
- Start: `shell/Session.qml:startNav` -> `shell/shell.qml:onNavStarted` -> `shell/OutputFocus.qml:acquire`, which asks the [compositor adapter](../compositors/adapter-interface.md) for the focused output and focuses the configured one first. The key surface is mapped once `OutputFocus.ready`. If the adapter has no command, or the call fails, the keys are just taken. *Why:* niri gives the keyboard only to surfaces on the focused output.
- `shell/OutputFocus.qml:next` runs one call at a time with a 1 s watchdog. Calls must stay short-lived, because children inherit the lock of `gamesnack run`.
- End: `shell/Session.qml:endNav` takes a reason. Only `escape`, `command` and `no focus` focus the previous output again (`OutputFocus.release`).
- Keys: `shell/KeyGrabber.qml:command` only maps; what a key does is a function of `Session.qml`. Hidden `TextInput`s take the typed text (dead keys, compose, input methods); `shell/KeyGrabber.qml:aim` picks which one. On the settings page `shell/KeyGrabber.qml:pageCommand` and `capture` apply, see [settings page](../settings/settings-page.md).
- Held keys must not go on to the next thing, so Enter, Escape and the letter keys ignore auto-repeat.

### Clicks while the keys are held

A click on the visible surface (keyboard `None`) makes niri take the keyboard from the on-demand key surface, and Qt cancels the click. So:

- Every control acts on **press** while navigation mode is on, and on release at rest (`shell/ui/Press.qml:activateOnPress`; `Card.qml` does its own). A control that does not end the mode calls `Session.keysTaken()`. Do not add a control without both, or one click on it ends a session asked for ([details](../../../docs/layer.md#a-click-on-a-control-during-navigation-mode)).
- `shell/KeyGrabber.qml:reclaim` answers `keysTaken` by unmapping and mapping (`remap`). It does nothing only for automatic mode on a compositor that gives the keys back by itself (`keysComeBack`, true on niri, false on [Mango](../compositors/mango.md)).
- The focus-loss check (the `loss` timer in `KeyGrabber.qml`) waits 100 ms. Do not judge the loss at once. *Why:* QtWayland holds back presses, so the keyboard can be gone before the control has had the press (commit `61d8c7d`).

### Other traps

- For a session asked for, the loss counts only after the keys have arrived once (`hadFocus`), and with no keys within 1 s the mode ends ("no focus": fullscreen window or overview). [Automatic mode](automatic-mode.md) does neither.
- A dying key surface must not end the next session: `shell/Session.qml:navRound` against `shell/KeyGrabber.qml:round`, checked in `drop` and on every key.
- Some niri actions activate another window and leave the keyboard on the layer surface, so `shell/shell.qml:onWindowActivated` and `onWorkspaceFocused` end a session that was asked for. Moving to the configured output (what `acquire` does) must not count.
- When the mode ends, for any reason, search field and facts close and the search is cleared (after a launch, once the launch is over). *Why:* without the keyboard nothing can edit it, and a filtered shelf looks as if games were gone.

Tests: `tests/shell/keys.test.sh`, `tests/shell/focus.test.sh`, `tests/shell/output.test.sh`, `tests/mango/manual.test.sh`.

## Using it

`gamesnack nav` (toggles; or `on`, `off`) from a shell or a hotkey; the search button also turns it on. Key table: [usage](../../../docs/usage.md#navigation-mode); per-state detail: [Keys](../../../docs/layer.md#keys). It ends on Escape, `nav off`, a launch, a lost output or putting GameSnack away. A session asked for also ends on a click elsewhere or a window or workspace change; [automatic mode](automatic-mode.md) ends when its desktop is left. `nav` brings a put-away GameSnack back first (`shell/shell.qml:setNav`).

## Related links

- [Automatic mode](automatic-mode.md)
- [Gamepad](gamepad.md)
- [Compositor adapters](../compositors/adapter-interface.md), [niri](../compositors/niri.md), [Mango](../compositors/mango.md)
- [Settings page](../settings/settings-page.md)
- [Desktop surface](../shelf/desktop-surface.md)
- [Keyboard focus](../../../docs/layer.md#keyboard-focus)
