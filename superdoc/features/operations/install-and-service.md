# Install and service - `install.sh` and the systemd unit

`install.sh` installs GameSnack for the current user and follows the [ritz-get program spec](https://github.com/Ritze03/Ritz-get/blob/main/SPEC.md), version 1. The clone stays the program: outside it there are only symlinks into it.

| Outside the clone | Points to |
| --- | --- |
| `~/.local/bin/gamesnack` | `bin/gamesnack` |
| `$XDG_CONFIG_HOME/systemd/user/gamesnack.service` | `build/gamesnack.service`, generated |

`systemctl enable` adds its own link under `graphical-session.target.wants/`.

## How it works

`install.sh` is ritz-get's `template/install.sh` with only the per-program section changed. *Why:* the spec owns the rest (arguments, root refusal, exit codes, `link`, `unlink_ours`); do not edit it here. POSIX sh, so `backend/lib/compositor.sh` cannot be sourced.

**Install**, in order:

1. `install.sh:check_tools`: every missing tool is a `missing:` line and exit 3. Then the refusals (exit 1): a checkout path with a control character, `"` or `\` (*Why:* a unit cannot take it safely), and files which are not ours. Nothing has changed yet.
2. `install.sh:build`: meson into a fresh `build/meson/`, then `build/shortcuts2json` and `build/gamesnack-pad` are renamed over the old ones. *Why* fresh: a meson directory holds absolute paths and does not survive a moved clone. A failed build exits 1 and keeps the old programs. meson, ninja and a C compiler are required; SDL3 is optional (`note:`, no `gamesnack-pad`). The messages of meson are in `build/meson.log`.
3. `install.sh:write_unit`, `install.sh:install_files`: the links, then the user manager if `systemctl --user show-environment` answers: `enable --now` on a first install (no command link before), `try-restart` later. Without a manager, or without a unit of ours to restart, a `restart:` line.

**The user's opt-out.** A later run links the unit only if `gamesnack.service` is still there. `systemctl disable` removes the link of a linked unit, so disabling keeps it away for good; `systemctl --user enable --now <clone>/build/gamesnack.service` brings it back. A masked unit is left alone.

**What is ours.** A command link to any `*/bin/gamesnack` or a dead one, a unit link to any `*/build/gamesnack.service` or a dead one: they are moved to this clone. *Why:* a moved clone, or a new one beside an old checkout, takes over. A real unit file is ours only if its first line is the marker (`install.sh:marker`), which the installer before ritz-get wrote; it is replaced by the link. Anything else is refused. Keep the marker as the first line of the template.

**The unit** (`systemd/gamesnack.service.in`; `@ROOT@` is filled in, escaped for `%` and `$`):

- `ConditionEnvironment=|NIRI_SOCKET` / `|MANGO_INSTANCE_SIGNATURE` / `|HYPRLAND_INSTANCE_SIGNATURE`: under another desktop the start is skipped without an error. It needs the variable in the environment of the systemd user manager.
- `PartOf`, `After`, `Requisite=graphical-session.target`: it lives with the graphical session.
- `ExecCondition` runs `systemd/check-free.sh`: exit 1 while another GameSnack holds the session lock, so there is no failure and no restart loop. Do not change the lock file name there or in `bin/gamesnack:run` alone.
- `Restart=on-failure`, at most 5 starts in 60 s. No `RestartSteps`, see [docs/layer.md](../../../docs/layer.md#after-a-crash).

**Remove** (`install.sh:remove_files`): only links into this clone. Only if the unit is one of them is the service disabled and stopped (*Why:* removing a second clone must not stop the first's). Config, data, cache, `build/` and the clone stay. [Hotkey](../settings/hotkeys.md) files beside the compositor's config are not touched (*Why:* the spec forbids editing user config); a `note:` names them. A real unit file of the old installer stays, with a `note:`.

**Start menu.** `gamesnack.desktop` (`gamesnack show`) is installed by ritz-get when the user asks, never by `install.sh`.

**Do not**

- run it as root, *Why:* it installs for the current user only;
- write anything outside the clone but with `link`;
- add a tool the runtime needs without adding it to `check_tools`, the fake tool list in `tests/install/lib.sh` and [docs/install.md](../../../docs/install.md#requirements).

**Tests** (`tests/install/`, throwaway `HOME` with fake `systemctl` and `meson`): `install.test.sh`, `safety.test.sh` (ownership, upgrade from the old installer), `uninstall.test.sh`, `unit.test.sh` (odd paths, the lock condition, unit conditions). ritz-get's `tests/spec-check.sh` checks conformance. Never run `install.sh` in a test with the real `HOME` or user manager.

## Using it

`./install.sh --install` and `./install.sh --remove`, from the clone; `--yes` as ritz-get passes it. Run `--install` again after an update or after moving the clone. Its manifest `data:` folders are `~/.config/gamesnack`, `~/.local/share/gamesnack` and `~/.cache/gamesnack`. Steps for users: [docs/install.md](../../../docs/install.md).

## Related links

- [Command line](cli.md)
- [Process model](../../architecture/process-model.md)
- [Build and test](../../architecture/build-and-test.md)
- [Hotkeys](../settings/hotkeys.md)
