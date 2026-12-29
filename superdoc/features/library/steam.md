# Steam - installed games from one Steam installation

`backend/adapters/steam.sh` reads Steam's text files and artwork and never writes to them.
Entries are `steam:<appid>`, launched with `steam steam://rungameid/<appid>`.

## How it works

- **Which installation:** `backend/lib/steam.sh:steam_root` takes the first of `~/.steam/steam`, the XDG data `Steam`, `~/.local/share/Steam`, then the Flatpak ones, that has `steamapps`. Only one is read. *Why this order:* `~/.steam/steam` is Steam's link to the one in use; Flatpak is last because the `steam` command of the launch line starts the native one.
- **Which account:** `backend/lib/steam.sh:steam_account` takes the last used one of `loginusers.vdf`, else the one whose `localconfig.vdf` changed last. Playtime and custom art come from it. [Shortcuts](non-steam-shortcuts.md) source the same file, so both read the same account.
- **Libraries:** the root and those in `libraryfolders.vdf`. One that is not available is skipped with a warning; a `libraryfolders.vdf` without its table fails the adapter.
- **Games:** `appmanifest_*.acf` with the bit of value 4 in `StateFlags` set. A manifest that cannot be read is skipped with a warning, so that game is missing from that scan. Repeated appids keep the newest.
- **Tools filter:** Proton, the Linux runtimes and redistributables are dropped by a list of appids and by name patterns (`tool` in `games_filter`). Do not loosen the patterns to a plain prefix "Proton", because games such as "Proton Pulse" must stay.
- **Times:** `lastPlayed` from the manifest, else from `localconfig.vdf`, because a manifest can say 0 for a played game. Playtime only from `localconfig.vdf`.
- **Art** (`art_filter`): the account's `config/grid` wins over `appcache/librarycache`, then the preferred file name, then the newest. The blurred hero and the landscape header are not used.
- **VDF parsing:** `backend/lib/vdf2json.awk` prints one JSON line per file, with `data` or `error`. Keys are lower-cased, because Steam does not keep their case stable. Run it with `LC_ALL=C`, so UTF-8 bytes pass unchanged.

## Using it

`GAMESNACK_STEAM_ROOT` names the Steam directory to read.

Tests: `tests/backend/steam.test.sh`, `tests/backend/vdf.test.sh`.

## Related links

- [Scanning](scanning.md) (the adapter contract), [launching](launching.md)
- [docs/library.md](../../../docs/library.md)
