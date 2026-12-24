# Development

[Back to the front page](../README.md)

## Tests

```sh
tests/run.sh          # all tests
tests/run.sh cli      # only test files whose path contains "cli"
```

A test file whose tools are missing is reported as `SKIP`.

| Tests | Need |
|---|---|
| with nested niri windows | a Wayland session, niri, `qs`, `ccorral`; most also `wtype`, some `pgrep`, `prlimit` or `gcc` |
| clicking in those windows | `gcc`, `wayland-scanner`, `pkg-config`, the wayland-client headers |
| building the native programs | a C compiler, meson and ninja |
| the controller helper | a C compiler, `pkg-config`, SDL3 development files |
| Lutris | `sqlite3` |
| moving to another monitor | `sway`, `qs`, `grim`, `gcc`, `wayland-scanner`, `pkg-config`, the wayland-client headers; opens no window in your session |
| left alone (takes over a minute) | as for the nested niri windows; a virtual gamepad if SDL3 development files are present |

Do not use the nested windows while they run.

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

## Technical details

Details of the surfaces, keys, focus, gamepads, scanning, launching and state:
[layer.md](layer.md).
