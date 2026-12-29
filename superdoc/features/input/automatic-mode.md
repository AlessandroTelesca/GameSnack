# Automatic mode - navigation on an empty desktop

While GameSnack's output is the focused one and shows no window, [navigation mode](navigation-mode.md) turns itself on, so keys and pad work without a command.

## How it works

- `shell/AutoNav.qml` decides it. `desktop` = shown, `automaticSupported`, `connected`, focused output is the configured one, no focused window, `isEmpty(output)`; all from the [compositor adapter](../compositors/adapter-interface.md). `wanted` adds the setting, not `held`, not `launched`. A start waits 120 ms, so a passing empty workspace does nothing.
- Do not send automatic mode through `OutputFocus.qml` and never move focus for it (`shell/shell.qml:onNavStarted` skips it when `autoNav.auto`). *Why:* the user may have left for another output before the compositor answers, and would be pulled back.
- The key surface asks for the adapter's `autoFocus`: `exclusive` on niri, `on-demand` on Mango. *Why:* niri honours exclusive focus on the bottom layer only while no window has the focus, and other surfaces borrow the keys and give them back (commit `8819bc6`). On Mango exclusive would sit above windows and launchers, so the keys must be fetched back, see [Mango](../compositors/mango.md) (commit `9fef1f7`).
- Losing the keyboard does not end it, and there is no 1 s "no focus" timeout.
- Ends the user did not choose must go through `shell/AutoNav.qml:drop`, never straight to `Session.endNav`. *Why:* `onNavEnded` reads any other end as the user's: Escape or `nav off` sets `held` (stay off until the desktop is left), a launch sets `launched`.
- `AutoNav.held` is cleared by leaving the desktop, any start of the mode, or changing the setting. `shell/AutoNav.qml:hold` is `nav off` while the mode is already off. A pad wake that never gets the keys restores the hold (`holdIfUnheard`).
- `launched` follows `Session.launchingId`, also after a click at rest, so the mode stays off while a [launch](../library/launching.md) is on its way. After the 15 s launch wait it comes back; a late window still gets the keys on niri.
- Switching the setting off on the settings page keeps the mode until the page closes or the desktop is left (`shell/AutoNav.qml:leave`), or the keys would vanish under the user's hands.

Tests: `tests/shell/auto.test.sh`, `tests/mango/auto.test.sh`, `tests/mango/monitor.test.sh`.

## Using it

Focus GameSnack's monitor with an empty workspace. Escape or `gamesnack nav off` turns it off until the desktop has been left and is empty again. Start and end table: [Automatic mode](../../../docs/layer.md#automatic-mode).

## Options

| Config key | Default | Meaning |
| --- | --- | --- |
| `autoNavigation` | `true` | turn navigation mode on by itself |

## Related links

- [Navigation mode](navigation-mode.md)
- [Launching](../library/launching.md)
- [niri](../compositors/niri.md), [Mango](../compositors/mango.md)
- [Settings file](../settings/settings-file.md)
