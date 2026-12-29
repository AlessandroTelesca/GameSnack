# Process model - one shell per login session, short-lived helpers

GameSnack is one Quickshell process per Wayland session. It draws layer-shell surfaces only (never a window) and runs everything else as child processes.

## Processes

```
systemd user unit gamesnack.service  (or a terminal)
  bin/gamesnack run  --exec-->  qs --path shell          holds the session lock (fd)
    |
    |-- long-lived, setpriv --pdeathsig TERM
    |     niri msg --json event-stream      (niri)    compositor/Niri.qml
    |     mmsg watch all-...                (Mango)   compositor/Mango.qml
    |     build/gamesnack-pad               (gated)   Controller.qml
    |
    |-- jobs, setpriv --pdeathsig TERM, long ones stopped by a timer (not settings.sh check)
    |     backend/scan.sh        Scanner.qml    (start, every 5 min, after a window closes, ...)
    |     backend/artwork.sh     ArtFetch.qml
    |     backend/settings.sh    Settings.qml
    |     backend/manual.sh      OwnGames.qml
    |     backend/hotkeys.sh     Hotkeys.qml
    |
    |-- one-shot, must stay short-lived (they hold the lock)
    |     game start script      Launcher.qml       (killed after 3 s)
    |     focus commands         OutputFocus.qml    (1 s)
    |     layer query            KeyReturn.qml      (1 s, Mango)
    |     small mkdir/rename commands (Settings, UserState, Library)
    |
    '-- games: NOT children. A transient unit each in app.slice,
        or "setsid --fork" without a user manager
```

QML paths above are under `shell/`.

## Surfaces

| Namespace | Component | Exists while | Keyboard |
| --- | --- | --- | --- |
| `gamesnack` | `shell/DesktopLayer.qml` | the configured output is there and GameSnack is not put away (or still sliding out) | none |
| `gamesnack-keys` | `shell/KeyGrabber.qml` (1x1) | navigation mode | on-demand; in automatic mode what the adapter says (exclusive on niri, on-demand on Mango) |
| `gamesnack-handle` | `shell/Handle.qml` | put away | none |

All are on the bottom layer. `shell/shell.qml` creates them from `Variants` over `targetScreens`, which is empty while the output is missing: nothing is ever drawn on another one. State that must outlive a surface (`Session`, scanner, compositor adapter) lives outside the windows.

**First frame.** No surface exists before settings and user state are read and, for the design `dms`, its files (`shell/shell.qml:lookReady`). *Why:* the first frame must be the right one. The slide of put away moves by the clock in a `FrameAnimation` (`shell/shell.qml:mover`), because Qt's own animations run ahead while a new surface draws its first frames.

## The session lock

`bin/gamesnack:run` takes `flock` on `$XDG_RUNTIME_DIR/gamesnack.<display>.lock` and `exec`s `qs`, which keeps the descriptor. `systemd/check-free.sh` tests the same file. **Every child inherits the descriptor**, so a child that outlives the shell blocks the next start:

- long-running child: start it with `setpriv --pdeathsig TERM --` (the contract in `shell/compositor/Adapter.qml` says so too);
- short child without it: give it a watchdog and keep it short;
- anything that detaches: close the descriptors (the `setsid` branch of `shell/Launcher.qml:script`);
- a script with a lock of its own does not pass that on to background commands either (`9<&-` in `backend/scan.sh` and `backend/artwork.sh`; fd 9 is the script's lock, not the session's).

Do not start games as children or in the service, *Why:* they would end with it. See [launching](../features/library/launching.md).

## Crash, suspend, rest

- **Crash.** `bin/gamesnack:run` sets `QS_DISABLE_CRASH_HANDLER=1`. *Why:* a crash has to end the process so that systemd restarts it; with its crash handler Quickshell opens a window and relaunches itself. The unit restarts it after 1 s, at most 5 times a minute. Helpers die with it, games run on. `state.json`, `library.json` and `settings.json` are replaced atomically.
- **A helper dies.** The compositor adapter and the pad helper retry with growing delays (`shell/compositor/Niri.qml`, `shell/compositor/Mango.qml`, `shell/Controller.qml`). While the adapter is not `connected` there is no automatic mode and no gamepad.
- **Suspend and clock changes.** QML timers use the monotonic clock. Every comparison with `Date.now()` must also cope with the clock having been set back: clamp it, or treat a negative difference as over (`shell/Session.qml:release`, `shell/Scanner.qml:windowClosed`, `shell/ArtFetch.qml:waiting`, `shell/Launcher.qml:launch`, `shell/shell.qml:mover`).
- **At rest** nothing is drawn. Do not add a repeating timer or an animation that runs while idle; `tests/ui/idle.test.sh` and `tests/shell/alone.test.sh` count frames and CPU. The pad helper runs only while GameSnack is shown, the adapter is connected, no window has the focus (or navigation mode is on) and no launch is under way (`shell/Controller.qml:gate`).

Measured numbers and the reasons: [docs/layer.md](../../docs/layer.md#left-alone-crashes-the-monitor-suspend).

**Tests:** `tests/shell/crash.test.sh`, `resume.test.sh`, `monitor.test.sh`, `alone*.test.sh`, `launch.test.sh`, `tests/ui/idle.test.sh`.

## Related links

- [Command line](../features/operations/cli.md)
- [Install and service](../features/operations/install-and-service.md)
- [Compositor adapters](../features/compositors/adapter-interface.md)
- [Desktop surface](../features/shelf/desktop-surface.md)
- [Navigation mode](../features/input/navigation-mode.md)
- [Build and test](build-and-test.md)
