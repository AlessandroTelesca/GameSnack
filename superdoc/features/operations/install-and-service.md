# Install and service - `install.sh` and the systemd unit

`install.sh` installs GameSnack for the current user from a checkout. The checkout stays the program: only the link `~/.local/bin/gamesnack` and the user unit `gamesnack.service` are created, plus `build/`.

## How it works

**Install** (`install.sh:install`), in order:

1. Refuses a checkout path with a control character, `"` or `\`, *Why:* a systemd unit cannot take it safely.
2. `install.sh:check_tools` (exit 69 if one is missing), then `install.sh:check_ownership`. A missing niri and Mango is only a warning.
3. `install.sh:build`: meson into `build/`. A missing compiler, meson or ninja, or a failed build, is a note or warning, not an error.
4. Links the command, `install.sh:write_unit` (temporary file, then rename), `daemon-reload`, `enable`; with `--now` also `reset-failed` and `restart`.
5. Prints advice by `install.sh:installed_for`: the running compositor, or outside a session the installed one.

**Ownership.** `install.sh:check_ownership` stops with exit 73 rather than overwrite what it did not create. A unit is ours if it starts with the marker line and a `# Checkout: <dir>` line (`install.sh:unit_checkout`). Another checkout's unit or link is replaced only if that checkout is gone. Do not change the marker or the two-line head of `systemd/gamesnack.service.in` without handling units written by older versions.

**The unit** (`systemd/gamesnack.service.in`; `@CHECKOUT@` and `@ROOT@` are filled in, `@ROOT@` escaped by `install.sh:escape` for `%` and `$`):

- `ConditionEnvironment=|NIRI_SOCKET` / `|MANGO_INSTANCE_SIGNATURE`: under another desktop the start is skipped without an error.
- `PartOf`, `After`, `Requisite=graphical-session.target`: it lives with the graphical session.
- `ExecCondition` runs `systemd/check-free.sh`: exit 1 while another GameSnack holds the session lock, so there is no failure and no restart loop. Do not change the lock file name there or in `bin/gamesnack:run` alone.
- `Restart=on-failure`, at most 5 starts in 60 s. No `RestartSteps`, see [docs/layer.md](../../../docs/layer.md#after-a-crash).

**Uninstall** (`install.sh:remove`): ownership check, `disable --now` (if that fails, nothing is removed), removes unit and link, then `backend/hotkeys.sh uninstall` removes the [hotkeys](../settings/hotkeys.md) set on the settings page. An included hotkey file is emptied, not deleted. Settings, data, cache, `build/` and the checkout stay.

**Do not**

- run it as root (exit 77), *Why:* it installs for the current user only;
- add a tool the runtime needs without adding it to `check_tools`, the fake tool list in `tests/install/lib.sh` and [docs/install.md](../../../docs/install.md#requirements). `setsid` is listed there as required but not checked (it is only the fallback of `shell/Launcher.qml`).

**Tests** (`tests/install/`, throwaway `HOME` with fake `systemctl` and `meson`): `install.test.sh`, `safety.test.sh` (ownership), `uninstall.test.sh`, `unit.test.sh` (odd paths, the lock condition), `compositors.test.sh` (messages and unit conditions).

## Using it

`./install.sh [--now] [--dry-run]` and `./install.sh --uninstall [--dry-run]`, from the checkout. Run it again after an update or after moving the checkout (delete `build/` first). Steps for users: [docs/install.md](../../../docs/install.md).

## Related links

- [Command line](cli.md)
- [Process model](../../architecture/process-model.md)
- [Build and test](../../architecture/build-and-test.md)
- [Hotkeys](../settings/hotkeys.md)
