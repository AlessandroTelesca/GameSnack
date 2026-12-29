# Command line - `gamesnack`

`bin/gamesnack` is the one entry point: it runs the shell, drives the running one through Quickshell IPC, and passes library changes to the backend.

## How it works

| Command | Function in `bin/gamesnack` | What happens |
| --- | --- | --- |
| `run` | `bin/gamesnack:run` | takes the session lock, then `exec qs --path shell` (see [process model](../../architecture/process-model.md)) |
| `nav [on\|off\|toggle]` | `bin/gamesnack:nav` | IPC `navOn` / `navOff` / `navToggle` |
| `hide`, `show`, `toggle` | `bin/gamesnack:place` | IPC `hideShelf` / `showShelf` / `toggleShelf` |
| `settings` | `bin/gamesnack:settings` | IPC `openSettings` |
| `status` | `bin/gamesnack:ipc` | prints the reply of IPC `status` |
| `refresh` | `bin/gamesnack` main `case` | `exec bash backend/scan.sh`; needs no session, a running shell notices the new file |
| `add`, `edit`, `remove`, `list`, `art`, `--json ...` | `bin/gamesnack:manage` | `backend/manual.sh`, then a scan after `add`, `edit`, `remove`, `art` |

**Reaching the running shell.** `bin/gamesnack:ipc` runs `qs ipc --path <checkout>/shell call gamesnack <function>` and takes the first line starting with `{`. So it only reaches the instance started from the same checkout in the same Wayland session.

- `bin/gamesnack:need_session` strips `$XDG_RUNTIME_DIR/` from `WAYLAND_DISPLAY` and forces `QT_QPA_PLATFORM=wayland`. Do not change either on one side only, *Why:* Quickshell records each instance's display connection and `ipc` only picks instances whose record equals the caller's.
- The user's own `QT_QPA_PLATFORM` is kept in `GAMESNACK_USER_QPA`; `shell/Launcher.qml` gives it back to games. Do not let the forced value reach a game.

**IPC targets.**

| Target | Where | Functions | When |
| --- | --- | --- | --- |
| `gamesnack` | `shell/shell.qml` | `status`, `navOn`, `navOff`, `navToggle`, `openSettings`, `hideShelf`, `showShelf`, `toggleShelf` | always |
| `gamesnack-settings` | `shell/shell.qml` | `get`, `rules`, `look`, `change` (never returns the artwork key) | `GAMESNACK_DEBUG=1` |
| `gamesnack-debug` | `shell/DesktopLayer.qml` | test hooks such as `report`, `view`, `ui`, `pad` | `GAMESNACK_DEBUG=1`, and only while the surface exists |

- Every `gamesnack` function returns the same JSON (`shell/shell.qml:statusJson`): `nav`, `selected`, `selectedId`, `games`, `output`, `visible`, `hidden`, `category`, `search`, `settings`. `hidden` means **put away**, not hidden games. The CLI matches the text `"visible":false` and `"hidden":false` in it, so keep the JSON compact.
- Do not name an IPC function `show`, because `qs ipc call` takes it for its own command. Hence the `...Shelf` names.
- Despite the names, `hideShelf`, `showShelf` and `toggleShelf` put away or bring back all of GameSnack (`shell/shell.qml:putAway`), not just the shelf.
- `bin/gamesnack:place` builds the IPC name from the command (`"${command}Shelf"`), so renaming a command or a function means renaming both.
- `nav` and `openSettings` bring GameSnack back from being put away first (`shell/shell.qml:setNav` and the `openSettings` IPC function).

**Own games.** `bin/gamesnack:manage` reads the arguments only far enough to find the subcommand, then hands all of them to `backend/manual.sh`. Keep its list of value-taking options in step with `manual.sh`. A failed rescan is one line on stderr and still exit 0, *Why:* the change is saved, and stdout may be the single line of `--json`. See [own games](../library/own-games.md) and [scanning](../library/scanning.md).

**Exit status.** 64 usage; 1 no session, nothing running, or nothing shown because the output is missing. `refresh` and the own-game commands pass on the backend's status (75 = another scan or change is running).

**Tests.** `tests/cli.test.sh` (usage, exit codes, symlinked command, `refresh` and own games without a session; no compositor). IPC behaviour is exercised by the nested tests, for example `tests/shell/hide.test.sh`.

## Using it

`gamesnack help` lists every command. The command reference is in [docs/usage.md](../../../docs/usage.md#commands).

## Related links

- [Install and service](install-and-service.md)
- [Hotkeys](../settings/hotkeys.md) (binds that call these commands)
- [Navigation mode](../input/navigation-mode.md)
- [Put away](../shelf/put-away.md)
