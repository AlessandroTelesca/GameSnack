# Mango adapter - two watch streams and fetching the keys back

`shell/compositor/Mango.qml` implements the [adapter](adapter-interface.md) with `mmsg`; `shell/KeyReturn.qml` brings the keyboard back to [automatic mode](../input/automatic-mode.md). Tested headless only.

**Never start Mango from a session except through `tests/mango/mango.sh`**, because Mango otherwise stops the user's graphical session when it ends (head of that script).

## How it works

- `mmsg watch all-monitors` and `mmsg watch all-clients`, each line the whole state; both under `setpriv --pdeathsig`, restarted after 1, 2, 5, then 30 s. Either ending sets `connected` false.
- A monitor is empty if it is not in the overview (tag 0) and has no `is_visible` client: minimized, scratchpad and other-tag windows do not count.
- Mango takes a monitor name as a regular expression. `shell/compositor/Mango.qml:focusOutputCommand` anchors and escapes it; do not pass the bare name, or `DP-1` also matches `eDP-1`.
- Mango keeps naming a window focused while a layer surface has the keys, so `focusedWindowId` is null while `keysHeld`. That is applied with `Qt.callLater` on purpose: do not make it immediate, because ending the mode removes the key surface while it is still working out what this says.
- `autoFocus` is on-demand and `keysComeBack` false. *Why:* exclusive on the bottom layer would sit above windows and launchers. Mango gives an on-demand surface the keys on mapping and takes them for a window, another surface, a tag without windows or a config reload, and never returns them (commit `9fef1f7`).
- So `shell/KeyReturn.qml` (loaded only then) maps the key surface anew (`KeyGrabber.remap`) when automatic mode is wanted and the keys are away. A click on a shelf control is handled by `shell/KeyGrabber.qml:reclaim` instead, which on Mango remaps in automatic mode too, see [navigation mode](../input/navigation-mode.md).
  - `ask` runs `mmsg get all-layers` (baseline while the keys are here, check once lost). `newer` counts top/overlay surfaces not in the baseline; while any exist it waits, polling slower after a while. *Why:* a new mapping would take the keys from a merely on-demand launcher.
  - A tag switch overrides that for 1 s, and maps anew even if the surface believes it has the keys. *Why:* one that lost them the moment it got them may never hear of it (commit `cc37a40`).
  - `regain` gives up for 5 s after 4 bounces in 5 s, so it never fights for the keys in a loop.
  - An exclusive surface or a lock screen keeps the keys; it is retried on the next event.

Tests: `tests/compositor/mango.test.sh` (stub `mmsg` replaying `mango.recorded`, no Mango needed), `tests/mango/{auto,manual,monitor}.test.sh` (real headless Mango, `GAMESNACK_MANGO`).

## Using it

`mmsg` must be on `PATH`. Differences from niri a user notices: [install](../../../docs/install.md#mango).

## Related links

- [Adapter interface](adapter-interface.md)
- [Automatic mode](../input/automatic-mode.md), [Navigation mode](../input/navigation-mode.md)
- [Mango hotkeys](../settings/hotkeys-mango.md)
- [Mango's event streams](../../../docs/layer.md#mangos-event-streams)
