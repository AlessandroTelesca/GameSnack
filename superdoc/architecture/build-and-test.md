# Build and test

The QML and bash parts run from the checkout as they are; only two C programs are built. Tests are plain bash files, `tests/**/*.test.sh`.

## Never start Mango by hand

**Start Mango only through `tests/mango/mango.sh`.** Mango imports variables into the user's systemd and stops `graphical-session.target` when it ends, which **ends the user's login session**, unless `DBUS_SESSION_BUS_ADDRESS` is unset. The script gives it an environment, `HOME` and runtime directory of its own, checks that neither D-Bus nor systemd can be reached, and refuses otherwise. Do not weaken that guard. Two places run Mango outside it, both as `mango -p`, a config check: `backend/hotkeys.sh:mango_check` and, where a Mango is installed, `tests/backend/hotkeys-mango.test.sh`. That this starts nothing rests on the comment at `mango_check`; no test proves it.

## Never start Hyprland by hand

**Start Hyprland only through `tests/hyprland/hyprland.sh`.** With a seat of its own Hyprland imports variables into the user's systemd and stops `graphical-session.target` when it ends, and it runs the user's autostart. The script gives it its own environment, `HOME`, runtime directory and config, no seat (`LIBSEAT_BACKEND=none`) and no D-Bus, checks this, and refuses otherwise. Do not weaken that guard. `Hyprland --verify-config` starts no compositor but **runs the Lua** of the config, `hl.exec_cmd` and `os.execute` included: never give it the user's config.

## Build

```sh
meson setup build native && meson compile -C build
```

`native/meson.build` builds `shortcuts2json` (non-Steam games) and, only if SDL3 is found, `gamesnack-pad`. `install.sh` does this itself (`install.sh:build`).

## Run tests

```sh
tests/run.sh            # all
tests/run.sh backend/   # only files whose path contains the string
```

- `TEST_JOBS` (default 4) run at once. Exit 77 is `SKIP`: a skipped test proved nothing, so read the summary line.
- `tests/run.sh` gives each test its own `XDG_RUNTIME_DIR` and hides the session's display and compositor variables. It does **not** start a compositor; each test file does what it needs.
- `GAMESNACK_TEST_VISIBLE=1` shows the nested niri windows in your session; do not use the desktop meanwhile.
- `tests/syntax.test.sh` runs `bash -n` on every shell script not ignored by git.

| Suites | Need |
| --- | --- |
| `backend/`, `artwork/`, `manual/`, `launchers/`, `shortcuts/`, `install/`, `cli`, `syntax` | no compositor, only the usual tools (`shortcuts/` and `manual/duplicates` need gcc or clang with the sanitizers, `launchers/` needs `sqlite3`; some cases want `sqlite3`, `gio`, `openssl`, `systemd-analyze`, meson). `backend/hotkeys.test.sh` needs `niri` installed (not running); `backend/hotkeys-mango.test.sh` stubs Mango, but with `GAMESNACK_MANGO` or an installed `mango` also runs the real one as `mango -c <temporary config> -p` |
| `pad/` | a C compiler; SDL3 development files for all but `logic.test.sh`; meson and ninja for `build.test.sh`; no real pad |
| `compositor/*`, `shell/typed` | `qs`; `compositor/mango` also `setpriv`, `compositor/hyprland` `jq` |
| `shell/*` (but `typed`, `monitor`), `ui/*` | nested niri in a headless sway: `niri`, `sway`, `qs`, `ccorral`, `jq`; many also `wtype`, `gcc`, `wayland-scanner`, `pkg-config` with the wayland-client headers, `pgrep`, `grim`, ImageMagick, `wl-clipboard`; see each test's `needs` |
| `shell/monitor` | a headless sway of its own, no niri |
| `mango/*` | `mango` and `mmsg` (or `GAMESNACK_MANGO=<dir>`), `qs`, `ccorral`, `wtype`, `jq`; some also `grim`, `pgrep`, `gcc`, `wayland-scanner`, `pkg-config` |
| `hyprland/*` | `Hyprland` (or `GAMESNACK_HYPRLAND`), `niri`, `sway`, `qs`, `ccorral`, `wtype`, `jq`; some also `pgrep`, `gcc`, `wayland-scanner`, `pkg-config` |
| by hand only | a real gamepad, Mango on a real screen, two monitors, a real panel, launcher and lock screen |

The nested tests require `ccorral` on `PATH`.

## The harnesses

- `tests/nested/nested.sh -- COMMAND` runs a throwaway niri as a window of a headless sway and points `WAYLAND_DISPLAY` and `NIRI_SOCKET` at it. It runs nothing if it cannot be sure that these are not the live ones. The D-Bus session and `systemctl --user` stay the real ones.
- `tests/mango/mango.sh -- COMMAND` runs a headless Mango; `MANGO_OUTPUTS`, `MANGO_EXTRA`, `GAMESNACK_MANGO`.
- `tests/hyprland/hyprland.sh -- COMMAND` runs a Hyprland inside a niri inside a headless sway; `HYPRLAND_OUTPUTS`, `HYPRLAND_EXTRA` (Lua), `GAMESNACK_HYPRLAND`. *Why three:* Hyprland gets its graphics device only from the compositor around it, and wants a newer `xdg_wm_base` than sway offers. Its runtime directory is short and outside the one of `tests/run.sh`, as Hyprland's socket paths are long.
- `tests/shell/lib.sh:enter_nested`, `tests/mango/lib.sh:enter_mango` and `tests/hyprland/lib.sh:enter_hyprland` restart the test inside them, with private settings, data, cache and state, no scans, no pad and no network. Also there: `wait_for`, `expect`, `status_is`, `press`, `log_clean`.
- Helpers per folder: `tests/{pad,install,backend,manual,launchers,artwork,shortcuts}/lib.sh`.
- `GAMESNACK_*` variables in `shell/` shorten waits and swap scripts for tests; `GAMESNACK_DEBUG=1` opens the debug IPC targets (see [command line](../features/operations/cli.md)).

## Traps

- A long `TMPDIR` breaks the tests which put sockets below it (`compositor/*`): keep it short.
- A Quickshell built against an older Qt warns at start, which fails `log_clean` and the warning counts; the Hyprland tests allow that line, others do not.
- **Launch tests create units in the real user systemd manager** (`app-gamesnack-*`); `tests/shell/launch.test.sh` stops its own by name. Any test that starts a game must not leave it running.
- The spare key that `tests/shell/lib.sh:press` sends with each key must not be `F14`, *Why:* a text field takes it for Undo. Do not call `wtype` for keys without `press`: niri does not resend an equal keymap, and a new surface then reads `Right` as `Escape`.
- niri reads physical keys, so hotkey presses use `tests/nested/vkey.c`, not `wtype`.
- A new test that needs a tool must list it in `needs` or `skip`, or it fails where it should be skipped.

More on what each file covers: [docs/layer.md](../../docs/layer.md#testing) and [docs/development.md](../../docs/development.md).

## Related links

- [Process model](process-model.md)
- [Install and service](../features/operations/install-and-service.md)
