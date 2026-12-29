# Controller remap - which button does what

The Controller section of the settings page: choose an action, then press the pad button that should do it. The mapping is the `buttons` setting. How the pad is read is in [Gamepad](../input/gamepad.md).

## How it works

- `shell/ui/PaneController.qml` lists one row per action and `Reset all buttons`. It is the `pad` section of `SettingsPage`.
- **The wait:** `capture` sets `Controller.capturing`. While it is set, `shell/Controller.qml:press` emits `captured(name)` with the raw button name and runs no action.
- The press that opened the wait is not its answer: `Controller.opening` holds the buttons that were down when it began.
- A press is taken only while `mayAct` holds (navigation mode, keyboard, no focused window).
- **It ends without a change** on Escape, Cancel, 10 s, moving the focus, closing the page, losing the keyboard and unplugging the last pad. `Controller` also clears `capturing` whenever `settingsOpen` turns false. Keep that: nothing may wait for a button without the page.
- Losing the keyboard stops it only after 500 ms (`lost`). *Why:* the keyboard goes for a moment when a click makes the key surface anew.
- **Swap:** `give` puts the action on the pressed button and moves what that button did to the button that gave it up. Both go in one patch (`page.putButtons`). *Why:* `settings.sh` checks the map after each change, and half of a swap could leave a required action without a button and be refused.
- A change that would leave `accept`, `back` or `settings` without a button is refused, on the page (`change`) and again in `backend/settings.sh` (`unreachable`). The d-pad is fixed (`fixedButtons`).
- The default map, action names and these rules exist twice, in `shell/Settings.qml` and `backend/settings.sh`, see [Settings file](settings-file.md).
- A new action needs: `actionNames` and `actions` (both rule copies), an entry in `Controller.actions`, `actions` and `names` in the pane, and the action lists in `docs/settings.md` and `docs/layer.md`.

## Using it

`Change` on a row, then press a button. The row says what moved. `Reset` puts one action back on its default button, swapping in the same way. A button that another program takes (Steam may take Guide) is never seen; the 10 s cover that.

## Options

`buttons` stores only what differs from the defaults.

| Button | Default action |
| --- | --- |
| `a` | `accept` |
| `b` | `back` |
| `x` | `details` |
| `y` | `favorite` |
| `lb`, `rb` | `previousCategory`, `nextCategory` |
| `start` | `settings` |
| `guide` | `nav` |
| `back` (Select) | `""`, nothing |

Tests: `tests/shell/capture.test.sh`. See also [docs/layer.md](../../../docs/layer.md#controller).

## Related links

- [Gamepad](../input/gamepad.md)
- [Settings page](settings-page.md)
