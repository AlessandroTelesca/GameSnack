# Non-Steam shortcuts - games the user added to Steam

"Shortcuts" here are Steam's non-Steam games, not hotkeys. `backend/adapters/shortcuts.sh` lists those
of the last used account as `shortcuts:<appid>`.

## How it works

- Installation and account are chosen as for [Steam](steam.md), by `backend/lib/steam.sh`.
- `config/shortcuts.vdf` is binary; `native/shortcuts2json.c` turns it into JSON. It exits 1 and prints nothing on a malformed file.
- If the file exists and the program is not built, the adapter fails, so the previous entries are kept.
- Hidden shortcuts are left out. One without a name, program or stored appid is skipped with a warning. Of several with one appid, the last played is kept.
- A game is always started through Steam (`steam steam://rungameid/<gameid>`), never with its own command line.
- `gameid` is the 64-bit launch id and stays a string, because JSON readers may round it. `localconfig.vdf` names a shortcut by the appid as a signed 32-bit number.
- Art comes from the account's `config/grid` only.
- **`starts`** (`backend/adapters/shortcuts.sh:starts`): if the program or the launch options hold a `lutris:` or `heroic://launch` URL as a word of its own, and exactly one such URL, the entry names that game and [scanning](scanning.md) joins the two. Do not guess from anything else there, because both fields are free text.

## Using it

Needs the native build (`meson setup build native && meson compile -C build`).
`GAMESNACK_SHORTCUTS2JSON` names another program, `GAMESNACK_STEAM_ROOT` another Steam directory.

Tests: `tests/shortcuts/{adapter,parse,fuzz,build}.test.sh`, `tests/manual/duplicates.test.sh`.

## Related links

- [Scanning](scanning.md), [Steam](steam.md), [Lutris](lutris.md), [Heroic](heroic.md)
