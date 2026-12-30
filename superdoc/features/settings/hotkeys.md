# Hotkeys - global keys written into the compositor's config

Five actions can have a key that works everywhere: `toggle` (show or hide), `show`, `hide`, `nav` (keyboard navigation) and `settings`. *Why separate `show` and `hide`:* the user binds one key for each by hand. Only the compositor can have such keys, so GameSnack writes them into a file of its own that the compositor's config includes. This page covers the flow and niri; Mango is in [Hotkeys on Mango](hotkeys-mango.md).

## How it works

### The flow

- `shell/ui/PaneBehaviour.qml` `capture` sets `Session.keyWanted`; `shell/KeyGrabber.qml:capture` hands each press to `Session.keyTaken` (key, scan code, modifiers). Plain Escape gives up.
- `shell/Hotkeys.qml` runs `backend/hotkeys.sh --json <command>`, one at a time, input on stdin. Commands: `status`, `check`, `set`, `remove`, `reload` (status, after telling the compositor to read its config again).
- `check` names the combination and says whether it can be set. If `needsInclude`, `shell/ui/PaneInclude.qml` asks (`Cancel` in focus): `Add the line and set …` runs `set` with `include: true`, `I'll do it myself` with `manual: true`. With neither, `set` exits 73.
- `backend/hotkeys.sh` is the only code that knows compositor configs. Others than niri and Mango exit 69, and the page shows the commands to bind by hand. A compositor is the functions listed above `niri_paths` (`NAME_paths`, `_read_config`, `_read_ours`, `_written`, `_try`, `_apply`, `_blocked`, `_reload`), its name in `supported` and `state`, and nothing on the page.
- Only the actions, the command path and combinations that pass the rules reach the file. Keep it so: nothing from the input is run.

### The line added by the user

- **Manual is derived, not stored:** our file exists and the config does not include it (`manual` in `status`). `set` then writes our file only (`manual_apply`), without asking; `include: true` still overrides. *Why:* one setting less to get out of step with the files. A `set` with `include: true` which fails removes the file it has just made (`made`), so that a failure does not turn into manual.
- `shell/ui/PaneBehaviour.qml` then shows the row `manual` (`Set, but your config does not load … yet.`), which opens `shell/ui/PaneManual.qml`: our file, the line with its full path (`manualLine`), `where` and `why`, `Copy the line` (`Quickshell.clipboardText`), `Check again` (`reload`), `Add the line for me` where possible, and the plain commands.
- **The line can go in any file**, so it has the full path. Includes are followed by the same walk as ever.
- **Where the line cannot be added** (`auto_blocked`: no config, a link to nothing, unreadable, read-only, Mango's TOML) `blocked` says why and `check` still succeeds, so that the page offers manual alone. A config which niri refuses is only found on `set`; the user can then choose manual.
- Our file is checked alone on niri (`niri_try`), so the user's config does not matter. It is only refused if `obstacle` finds a reason: an unwritable directory, or on Mango a path a bind cannot take.
- On niri a bind of the user's before our line loses, after it wins; `wins` (`first`, `last`) says which side counts for `theirsWin`.

### Names and refusals

- The `keys` jq makes an XKB name from the press: the key **without Shift**, as compositors match it (by key place for German and US layouts). `refusal` wants Super, Ctrl or Alt, or an F key, and refuses Ctrl with a key GameSnack uses itself.
- `walk` reads the niri config and its includes (depth below 10) with an awk KDL reader and lists every bind except our file's. `taken_by` finds one with the same combination; `set` refuses it (`refuse_key`).
- Our own file is read back by the bind title on niri (`niri_read_ours`, `title`) and by the trailing action word on Mango (`mango_read_ours`). Do not rename either without reading the old form too, because the existing hotkeys would read as unset and be dropped on the next write.

### niri

- File: `gamesnack.kdl` beside niri's config (`NIRI_CONFIG`, else `niri/config.kdl` under the config home). Line: `include "gamesnack.kdl"`.
- The line goes **at the top** (`with_line`; by hand `include "/full/path/gamesnack.kdl"`). *Why:* niri lets the later of two binds win, so what the user binds comes later and wins. The reverse is true on Mango.
- `niri_apply` runs `niri validate` on the config as it is, then on a copy that includes the new file, and only then moves the new hotkey file into place. If the include line is being added, the new config is validated after that and before it replaces the old one (on failure the hotkey file stays, not included). A copy of the config is kept (`backup_name`). A linked config is written through; a read-only one is left alone (`writable_config`).
- If the file is included but missing, `niri_apply` writes an empty one first, because niri refuses its config without it.
- **The hotkey file is never deleted**, only emptied (`do_remove`): a config may load it in a way the walk does not see. There is no uninstall command. *Why:* uninstalling is not to touch the user's config, and a deleted file that is still included breaks it.

## Using it

Settings, Behavior: `Set` on a row and press the keys (or bind `gamesnack toggle|show|hide|nav on|off|toggle|settings` yourself); `Remove` (or Delete) takes one away. A combination another program already has never reaches GameSnack: if nothing happens, it is taken. User view: [docs/usage.md](../../../docs/usage.md#hotkeys). The bound command is `gamesnack <action>`, see [CLI](../operations/cli.md).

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
