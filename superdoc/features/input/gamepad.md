# Gamepad - the shell side of pad control

`shell/Controller.qml` runs the [pad helper](pad-helper.md) and turns its lines into `Session` functions, only while the desktop really has the focus.

## How it works

- The helper reads pads during games too, so it is guarded twice (head of `Controller.qml`). Do not drop either guard.
  - `shell/Controller.qml:gate`: shown, adapter `connected`, no focused window or `navActive`, no launch on its way. While closed the helper is stopped and anything it still says is dropped, checked per line (`feed`).
  - `shell/Controller.qml:mayAct`: gate, `navActive`, the key surface of this session has the keyboard, no focused window. *Why:* a lock screen or a launcher also leaves no focused window.
- Outside navigation mode only the buttons mapped to `nav` or `settings` work (by default `guide` and `start`; `wakes` in `actions`), and only with an empty focused output (`shell/Controller.qml:mayWake`). They ask for the mode (`shell/shell.qml:onNavRequested`); the press is used up. From the empty desktop of another output the focus moves over, as `nav` does.
- What starts a game or takes the keyboard waits `confirmDelay` (100 ms) and looks again. *Why:* the news of a new window and the helper's line arrive on different pipes.
- `shell/Controller.qml:repeat` acts only if the matching `press` acted (`Controller.held`). A change of the mapping, `mayAct` going false or capturing cancels what is held.
- The helper starts 150 ms after the gate opens. Failures restart it after 1, 2, 5 then every 30 s (`shell/Controller.qml:failed`); exit 126/127 means it cannot run and no retry; too much output (over 200 lines a second or 200 characters without a newline) kills it. It runs under `setpriv --pdeathsig`, as it inherits the lock of `gamesnack run`.
- Backoff waits are clamped, because the wall clock can be set back.
- In automatic mode B with nothing open does nothing (`shell/Controller.qml:back`). *Why:* leaving would only leave the pad dead.
- `Controller.capturing` hands a press to the settings page instead of acting, see [controller remap](../settings/controller-remap.md).
- `shell/ui/Pads.js:button` names the button for the on-screen hints.
- A pad is not input for the compositor, so an idle daemon may lock while browsing. GameSnack never grabs the pad. See [Limits](../../../docs/layer.md#limits).

Testing: no test reads a real pad; the helper is tested against SDL virtual joysticks and the shell against a script. No record says a real gamepad was ever tried with it ([install](../../../docs/install.md#mango) says so for Mango). Tests: `tests/shell/controller.test.sh`, `tests/shell/controller-pad.test.sh`, `tests/shell/capture.test.sh`. The env var `GAMESNACK_PAD` names another helper; `gamesnack-debug pad` over IPC shows the gate state.

## Using it

Needs `build/gamesnack-pad` (SDL3) and a supported [compositor](../compositors/adapter-interface.md). Button table: [usage](../../../docs/usage.md#controller) and [Buttons](../../../docs/layer.md#buttons).

## Options

| Config key | Default | Meaning |
| --- | --- | --- |
| `buttons` | A accept, B back, X details, Y favorite, LB/RB category, Start settings, Guide nav | button to action; entries override the defaults. D-pad and stick are fixed; `accept`, `back`, `settings` must stay on some button |

## Related links

- [Pad helper](pad-helper.md)
- [Navigation mode](navigation-mode.md), [Automatic mode](automatic-mode.md)
- [Controller remap](../settings/controller-remap.md)
- [Gamepads](../../../docs/layer.md#gamepads)
