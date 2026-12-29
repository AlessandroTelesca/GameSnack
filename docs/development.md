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
| with a headless Mango (`tests/mango`) | `mango` and `mmsg`, `qs`, `ccorral`, `wtype`; some also `grim`, `pgrep` or `gcc` |
| the adapter for Mango, its hotkeys | `qs`; a stub stands in for Mango, with one the hotkeys are checked by it too |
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

## A headless Mango

`tests/mango/mango.sh -- COMMAND` runs a command inside a Mango without a screen,
in a home and runtime directory of its own, with a virtual keyboard which stays
(a headless Mango has none). `MANGO_OUTPUTS=2` gives it two monitors. It uses
the installed `mango`, or an unpacked one named by one variable:

```sh
GAMESNACK_MANGO=/where/it/is tests/run.sh mango   # holds usr/bin/mango and mmsg
```

Without either the tests are skipped.

**Never start Mango for a test in another way from inside your session.** With a
D-Bus session it puts its variables into systemd and, when it exits, stops
`graphical-session.target`, which ends your session. The script gives it none of
your environment and refuses to start if D-Bus or systemd could be reached.

For keys which Mango's binds are to see, `tests/nested/vkey.c` is run with
`VKEY_MODIFIERS=1`, as Mango does not work out the modifiers of a virtual
keyboard.

## Technical details

Details of the surfaces, keys, focus, gamepads, scanning, launching and state:
[layer.md](layer.md).
