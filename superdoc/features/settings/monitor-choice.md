# Monitor choice - the output setting and its 15 s trial

GameSnack shows on one output, named by the `output` setting. A change from the settings page is on trial: without a confirmation it goes back.

## How it works

- `shell/shell.qml:targetScreens` is the screen whose name matches `Settings.screenOf(output)`. While that output is not connected, nothing is shown.
- `shell/ui/PaneMonitors.qml` lists `Settings.outputs` and the configured one if it is not connected. Choosing closes the sub-page and calls `MonitorTrial.start(name)`. The Display row's `reset` to the default output goes through the same trial.
- `shell/MonitorTrial.qml` writes the setting and remembers `from` and `to`. `keep` forgets the trial; `revert` writes `from` back. The 15 s count only while `settings.output` equals `to`, that is from the change being in effect. A failed write, or another output written through `Settings.change` meanwhile, ends the trial. An edit of the file by other means (by hand, `settings.sh set`) does not: the countdown only stops and the trial stays open.
- *Why* there is a trial: the new monitor may be off, turned away or covered by a window, and then there is nothing to press.
- It lives in the shell, not in the page, so it runs out however the page is left.
- **On a change of output** `shell.qml` first calls `autoNav.drop("output gone")`, which ends navigation and closes the page, then `followMonitor`, which opens the page again: on the new monitor while on trial, or on the old one after `returning` (without the keyboard if the page had none, and not over a focused window).
- While `trial.active`, the page's `pane` is `shell/ui/PaneConfirm.qml`. `Go back` has the focus. *Why:* pressing twice on the old monitor must not keep the new one. Escape and B also revert.
- Do not count on `followMonitor` when the output is not connected: it returns at once while nothing is shown.
- A GameSnack restarted during the trial stays on the new monitor, because the file already holds it.
- A monitor that goes away takes the surfaces, navigation mode and all open panels with it; the same name coming back restores the shelf. See [docs/layer.md](../../../docs/layer.md#the-monitor).

## Using it

Settings, Display, Monitor, `Change`. Choose an output, then `Stay on <output>` or `Go back to <output>`. By hand, with no trial, from the checkout:

```sh
echo '{"output": "HDMI-A-1"}' | backend/settings.sh set
```

Output names come from `niri msg outputs`, or `mmsg get all-monitors` on Mango.

## Options

| Key | Default | Meaning |
| --- | --- | --- |
| `output` | `"DP-2"` | the output to show on; a fixed connector name, reason not recorded |

Tests: `tests/shell/page.test.sh` (the trial), `tests/shell/monitor.test.sh` (a monitor that goes and comes back). The trial length can be set for tests with `GAMESNACK_MONITOR_TRIAL_MS`.

## Related links

- [Settings file](settings-file.md)
- [Settings page](settings-page.md)
