# Development

[Back to the front page](../README.md)

## Tests

```sh
tests/run.sh          # all tests
tests/run.sh cli      # only test files whose path contains "cli"
```

The tests open no window on your desktop, and you can go on using it while they
run. To watch them, set `GAMESNACK_TEST_VISIBLE=1`: the nested niri windows then
open in your Wayland session. Do not use them while the tests run.

A test file whose tools are missing is reported as `SKIP`. The tests are not told
of the desktop's `XDG_CURRENT_DESKTOP` or a compositor's variables, so that they
run alike everywhere; `GAMESNACK_COMPOSITOR` (`niri`, `mango`, `other`) says which
adapter GameSnack is to use (see [Compositors](layer.md#compositors)).

| Tests | Need |
|---|---|
| with a nested niri | niri, `sway`, `qs`, `ccorral`; most also `wtype`, some `pgrep`, `prlimit` or `gcc` |
| the choice of the compositor | `qs` |
| clicking in it | `gcc`, `wayland-scanner`, `pkg-config`, the wayland-client headers |
| building the native programs | a C compiler, meson and ninja |
| the controller helper | a C compiler, `pkg-config`, SDL3 development files |
| Lutris | `sqlite3` |
| moving to another monitor | `sway`, `qs`, `grim`, `gcc`, `wayland-scanner`, `pkg-config`, the wayland-client headers |
| left alone (takes over a minute) | as for the nested niri; a virtual gamepad if SDL3 development files are present |

## Nested test session

Runs a command inside a throwaway niri, using `tests/nested/config.kdl`:

```sh
tests/nested/nested.sh -- niri msg outputs
```

The script starts a headless sway, with one 1920x1080 output which is shown
nowhere, and the niri as a window of it. It waits for the niri, points
`WAYLAND_DISPLAY` and `NIRI_SOCKET` at it, runs the command, stops niri and sway
and returns the command's exit code. It needs `ccorral` (a launcher that runs
processes in the `claude.slice` cgroup) on `PATH`. The D-Bus session and
`systemctl --user` are still those of your real session.

To see the niri, have it as a window in your current Wayland session instead:

```sh
GAMESNACK_TEST_VISIBLE=1 tests/nested/nested.sh -- niri msg outputs
```

Without `sway` and without that variable the script runs nothing and exits
with 77, so its tests are reported as `SKIP`.

## Technical details

Details of the surfaces, keys, focus, gamepads, scanning, launching and state:
[layer.md](layer.md).
