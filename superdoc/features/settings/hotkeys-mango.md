# Hotkeys on Mango - the same feature, another config format

The Mango half of `backend/hotkeys.sh`. The flow, the key names and the commands are in [Hotkeys](hotkeys.md).

## How it works

- **Config** (`mango_paths`): the file of `-c` of the running Mango (read from `/proc`, the pid being in the socket name in `MANGO_INSTANCE_SIGNATURE`, `mango_pid`), else `mango/config.conf` under `$HOME/.config`, else `config.toml` there. Our file is `gamesnack.conf` beside it; the line is `source=./gamesnack.conf`.
- **Line at the end** of the config (`mango_apply`; by hand `source=/full/path/gamesnack.conf`, any file, since Mango takes absolute paths). *Why:* Mango takes the first of two binds, so the user's own, which come earlier, win. niri is the reverse. A bind the user adds below our line loses, and the page says so (`theirsWin`).
- **Reading** (`mango_read_config`, `mango_walk`, `mango_lines`): `key=value` lines, followed through `source`/`source_optional`, with `var` expanded and `key_mode` tracked. Binds after our line are marked.
- **Writing** (`mango_written`): the binds under `key_mode=common`, then back to the mode in force at the include line. Do not drop that reset, because it would change the mode of what follows.
- **Taken keys:** `do_check` compares by name and also by the key code of the press, since Mango resolves names to codes. Then `mango_try` writes a temporary file and `mango_check` has `mango -p` read the config with it.
- `mango_judge` refuses what Mango says against the new file (not the "matched by keysym" note), and of the conflicts only one with the line being set, reported as taken. The user's own mistakes elsewhere are passed over. *Why:* Mango has no full check of a config: it passes over a line it cannot read.
- The file it checks is the config with ours sourced after it, or ours alone for a TOML or missing config (`mango_check`). `mango -p` runs with a runtime directory of its own. *Why:* its error log must not show up in the running Mango.
- **Refused:** Ctrl+Alt+F1 to F12 (`refuse_key`; Mango switches terminals), a GameSnack path with a quote, backtick, comma, `$`, backslash, control character or over 180 bytes (`mango_command_problem`), a config directory which cannot be written.
- **Only by hand** (`mango_blocked`): a TOML config (`mango_toml`) and no user config at all (a new `config.conf` would replace the whole system config). By hand the directory is made if it is missing; `config.conf` never is. A TOML config takes `source = "/full/path/gamesnack.conf"` above its first `[section]` (tried with `mango -p` 0.19.23), which the walk reads like any `source` line.
- `mango_reload` runs `mmsg dispatch reload_config` only with `auto_reload_config=0`. The page starts the keyboard again if the reload took it (`PaneBehaviour.reread`). By hand, the user's own edit is not picked up in that case, so `Check again` (`reload`) tells Mango once the line is found.

## Using it

Same as on niri: Settings, Behavior. User view: [docs/usage.md](../../../docs/usage.md#hotkeys).

Tests: `tests/backend/hotkeys-mango.test.sh` (stubs for `mango -p` and `mmsg`, real `mango -p` too if `GAMESNACK_MANGO` is set or `mango` is installed), `tests/mango/hotkeys.test.sh` (headless Mango). Never start Mango from a session other than through `tests/mango/mango.sh`, or it ends the session.

## Related links

- [Hotkeys](hotkeys.md)
- [docs/layer.md, Hotkeys in Mango's config](../../../docs/layer.md#hotkeys-in-mangos-config)
- [Mango](../compositors/mango.md)
