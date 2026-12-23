# GameSnack

A console-style game library for the desktop: drawn on the Wayland bottom
layer, under all windows, by its own Quickshell process on niri.

**Status: early development, phase A: desktop layer prototype.** There is no
library or user interface yet. This repository holds the scaffold, a CLI stub
and the test tooling.

## Requirements

- niri
- Quickshell 0.2.1 (`qs`)
- jq

## CLI

`bin/gamesnack help` and `bin/gamesnack version` work. `run`, `nav` and
`refresh` are not implemented yet.

## Tests

```sh
tests/run.sh          # all tests
tests/run.sh cli      # only test files whose path contains "cli"
```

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
