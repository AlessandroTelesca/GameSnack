# Launching - every game in its own systemd user unit

`shell/Launcher.qml` runs an entry's `launch` array as a transient unit, so the game is no child
of GameSnack.

## How it works

```
Session.qml:activate -> Launcher.qml:launch -> bash (Launcher.qml:script) -> systemd-run --user
  -> Launcher.qml:finished -> accepted: Session.qml:started | failed: Session.qml:couldNotStart
```

- *Why units:* as children of GameSnack, or in its service, games would end with it (`Launcher.qml` head, commit `8beb009`). `ExitType=cgroup` keeps the unit while a launcher's children run. The unit properties are explained in [docs/layer.md](../../../docs/layer.md#the-library-scanning-and-launching).
- The arguments are untrusted. Do not build them into the script text: they are passed as positional arguments, after `--`, with `--expand-environment=no`.
- **The program is looked up first**, with the game's `PATH` from `$HOME`, so a failure can be reported (commit `73c0530`). Exit 96 is "not installed", 97 "cannot be run". Only the first word is checked.
- The game gets GameSnack's environment minus what is private to the shell; `QT_QPA_PLATFORM` is restored to the user's value. Do not name script variables without the `gs_` prefix, because they could change one the game gets.
- **`setsid` fallback** when no user manager answers within 2 s. It closes all inherited descriptors first, because one is the lock of `gamesnack run`. The way is chosen before anything starts: never retry with the other one, or a game could start twice.
- The spawning process must stay short-lived for the same lock; a watchdog kills it after 3 s.
- A second start of the same game within 15 s, with no new window since, is ignored. The difference is checked to be >= 0, because the clock may be set back.
- `launchingId` is cleared by any new window, a failure, or after 15 s. What a program does once started is not reported.
- A failed start records nothing. `launch` returns false only for an entry without a command, and then nothing changes.
- An accepted start is recorded and the game keeps its place while on its way (`shell/Session.qml:started`, `release`).
- Activating ends navigation mode. [Automatic mode](../input/automatic-mode.md) tells a launch from other ways out by `launchingId` (`shell/AutoNav.qml`).

## Using it

`GAMESNACK_LAUNCH_WAIT_MS` changes the 15 s. The log says `gamesnack: launch <id> (<way>)` or
`cannot launch <id>: ...`. Environment for games: [docs/install.md](../../../docs/install.md#what-games-get).

Tests: `tests/shell/launch.test.sh`. It creates units in the real user systemd manager.

## Related links

- [Scanning](scanning.md) (where `launch` comes from)
- [Automatic mode](../input/automatic-mode.md), [process model](../../architecture/process-model.md)
