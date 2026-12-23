# GameSnack

A console-style game library for the desktop: drawn on the Wayland bottom
layer, under all windows, by its own Quickshell process on niri.

**Status: early development, phase A: desktop layer prototype.** It shows five
placeholder cards. There is no library yet, nothing can be launched, and there
is no autostart.

## Requirements

- niri
- Quickshell 0.2.1 (`qs`)
- jq (for the tests and the nested session)
- `flock` (util-linux)

## CLI

| Command | What it does |
|---|---|
| `bin/gamesnack run` | runs the desktop layer in the foreground; one per Wayland session |
| `bin/gamesnack nav [on\|off\|toggle]` | switches navigation mode (default: toggle) |
| `bin/gamesnack status` | prints JSON: `nav`, `selected`, `output`, `visible` |
| `bin/gamesnack help`, `version` | |

`refresh` is not implemented yet. `nav` and `status` reach the GameSnack that
was started from the same checkout in the current Wayland session, and exit
with status 1 if there is none.

## The desktop layer

The surface covers one output on the bottom layer (namespace `gamesnack`),
clear of the space bars reserve. Only the cards take pointer input; clicks
anywhere else go through. Hovering a card selects it, and clicking it only
writes `gamesnack: activate <index>` (counted from 0) to the log.

Keyboard focus is off until navigation mode is on. In that mode, Left and Right
move the selection, Enter activates and Escape leaves.

**Known limitation:** niri does not give the surface keyboard focus just because
navigation mode was switched on, so those keys have no effect yet.

## Settings

`~/.config/gamesnack/settings.json`, or under `$XDG_CONFIG_HOME`. The file is
optional, never written by GameSnack, and re-read when it changes.

```json
{ "output": "DP-2" }
```

`output` is the name of the output to show on (see `niri msg outputs`), `DP-2`
by default. While that output is not connected, nothing is shown; there is no
fallback to another one. A file that cannot be parsed is reported in the log,
and the defaults apply.

## Tests

```sh
tests/run.sh          # all tests
tests/run.sh cli      # only test files whose path contains "cli"
```

The layer test opens a nested niri window and is reported as `SKIP` when there
is no Wayland session.

## Nested test session

Runs a command inside a throwaway niri, shown as a window in your current
Wayland session, using `tests/nested/config.kdl`:

```sh
tests/nested/nested.sh -- niri msg outputs
```

The script waits for the nested niri, points `WAYLAND_DISPLAY` and
`NIRI_SOCKET` at it, runs the command, stops niri and returns the command's
exit code. It needs `ccorral` (a launcher that runs processes in the
`claude.slice` cgroup) on `PATH`. The D-Bus session and `systemctl --user` are
still those of your real session.
