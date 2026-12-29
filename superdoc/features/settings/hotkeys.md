# Hotkeys - global keys written into the compositor's config

Three actions can have a key that works everywhere: `toggle` (show or hide), `nav` (keyboard navigation) and `settings`. Only the compositor can have such keys, so GameSnack writes them into a file of its own that the compositor's config includes. This page covers the flow and niri; Mango is in [Hotkeys on Mango](hotkeys-mango.md).

## How it works

### The flow

- `shell/ui/PaneBehaviour.qml` `capture` sets `Session.keyWanted`; `shell/KeyGrabber.qml:capture` hands each press to `Session.keyTaken` (key, scan code, modifiers). Plain Escape gives up.
- `shell/Hotkeys.qml` runs `backend/hotkeys.sh --json <command>`, one at a time, input on stdin. Commands: `status`, `check`, `set`, `remove`, `uninstall`.
- `check` names the combination and says whether it can be set. If `needsInclude`, `shell/ui/PaneInclude.qml` asks (`Cancel` in focus), then `set` runs with `include: true`. Without that permission `set` exits 73.
- `backend/hotkeys.sh` is the only code that knows compositor configs. Each compositor has `NAME_paths`, `NAME_read_config`, `NAME_read_ours`, `NAME_written`, `NAME_apply`. Others exit 69, and the page shows the commands to bind by hand.
- Only the three actions, the command path and combinations that pass the rules reach the file. Keep it so: nothing from the input is run.

### Names and refusals

- The `keys` jq makes an XKB name from the press: the key **without Shift**, as compositors match it (by key place for German and US layouts). `refusal` wants Super, Ctrl or Alt, or an F key, and refuses Ctrl with a key GameSnack uses itself.
- `walk` reads the niri config and its includes (depth below 10) with an awk KDL reader and lists every bind except our file's. `taken_by` finds one with the same combination; `set` refuses it (`refuse_key`).
- Our own file is read back by the bind title on niri (`niri_read_ours`, `title`) and by the trailing action word on Mango (`mango_read_ours`). Do not rename either without reading the old form too, because the existing hotkeys would read as unset and be dropped on the next write.

### niri

- File: `gamesnack.kdl` beside niri's config (`NIRI_CONFIG`, else `niri/config.kdl` under the config home). Line: `include "gamesnack.kdl"`.
- The line goes **at the top** (`with_line`). *Why:* niri lets the later of two binds win, so what the user binds comes later and wins. The reverse is true on Mango.
- `niri_apply` runs `niri validate` on the config as it is, then on a copy that includes the new file, and only then moves the new hotkey file into place. If the include line is being added, the new config is validated after that and before it replaces the old one (on failure the hotkey file stays, not included). A copy of the config is kept (`backup_name`). A linked config is written through; a read-only one is left alone (`writable_config`).
- If the file is included but missing, `niri_apply` writes an empty one first, because niri refuses its config without it.
- **Never delete the hotkey file while the compositor's config still includes it.** `do_uninstall` (run by `install.sh` on uninstall) empties an included file instead and tells the user which line to remove. It handles niri and Mango, whichever runs. It sees only the config found from its own environment: with `NIRI_CONFIG` or Mango's `-c` unknown to it, it can leave the binds in place, or delete a hotkey file that the other config still includes (see [Hotkeys on Mango](hotkeys-mango.md)).

## Using it

Settings, Behavior: `Set` on a row and press the keys; `Remove` (or Delete) takes one away. A combination another program already has never reaches GameSnack: if nothing happens, it is taken. User view: [docs/usage.md](../../../docs/usage.md#hotkeys). The bound command is `gamesnack <action>`, see [CLI](../operations/cli.md).

## Options

| Variable | Default | Meaning |
| --- | --- | --- |
| `NIRI_CONFIG`, `XDG_CONFIG_HOME` | niri's own | which config is written |
| `GAMESNACK_LOCK_WAIT` | 10 | seconds to wait for another change |

Tests: `tests/backend/hotkeys.test.sh` (temporary config only), `tests/shell/hotkeys.test.sh` (end to end in a nested niri).

## Related links

- [Hotkeys on Mango](hotkeys-mango.md)
- [CLI](../operations/cli.md)
- [Install and service](../operations/install-and-service.md)
- [Settings page](settings-page.md)
