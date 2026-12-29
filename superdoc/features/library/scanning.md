# Library scanning - launcher adapters merged into library.json

`backend/scan.sh` runs one launcher adapter per source and writes the merged list to
`~/.cache/gamesnack/library.json` (safe to delete). The shell only reads that file. No network is used.

## How it works

```
Scanner.qml:scan -> scan.sh -> adapters/*.sh (parallel) -> art set by hand
  -> join_entries -> artwork.sh apply -> library.json -> Library.qml:apply -> Session
```

**Launcher adapter contract** (head of `backend/scan.sh`, enforced by `backend/scan.sh:contract`):

| Key | Value |
| --- | --- |
| `id` | `NAME:...`, unique within the adapter |
| `source` | `NAME`, the file name of `adapters/NAME.sh` |
| `title` | string |
| `lastPlayed`, `playtimeMin` | whole numbers >= 0 (unix seconds, minutes) |
| `cover`, `hero`, `logo` | absolute path, or `""` |
| `launch` | non-empty argument array |
| `aliases` (optional) | other names of this game |
| `starts` (optional) | id or alias of another source's game which this entry only starts |

- Do not add a key to an adapter without adding it to the jq check, because one extra key on one entry rejects the whole adapter. A new library key also needs the final `map({...})` of `join_entries` and `shell/Library.qml:entry`, else it is silently dropped. Keep it optional in the contract, because the previous library is filtered by the same check.
- Exit non-zero if you cannot tell what is installed: that source's entries of the previous library are kept. `[]` means nothing is installed. A rejected or failed adapter is handled the same way. Exit 1 only if all fail and there is no previous library.
- Each adapter gets no arguments, `/dev/null` on stdin and 30 s (`GAMESNACK_ADAPTER_TIMEOUT`).
- Keep `9<&-` on every child of `scan.sh`, because fd 9 is the scan lock and a child would hold it.
- One scan at a time (`flock` on the cache directory, exit 75). The file is renamed into place, and only when it differs. `--stdout` takes no lock.
- A source switched off in `settings.json` (`sources`) is not run and its old entries are dropped. An unreadable or invalid setting scans everything.

**Art and duplicates** (`backend/scan.sh:join_entries`):

1. Pictures set by hand (`games.json`, see [own games](own-games.md)) replace the adapter's, if the file exists and is not empty.
2. An entry with `starts` is dropped if that name matches exactly one game, of a different source. Only entries without `starts` can be targets. The target takes the dropped entry's art where it has none, and the larger `lastPlayed` and `playtimeMin`.
3. `aliases` and `starts` are stripped, entries are sorted by id, and [downloaded art](online-artwork.md) fills what is still `""`.

Two consequences of this order, as the code stands:

- Entries kept from the previous library have no `aliases`, so while a launcher's adapter fails, a shortcut that names its game by alias only is listed twice (by id it still joins).
- While `games.json` cannot be read, pictures set by hand for launcher games are left out of the scan.

Only `scan.sh` writes `library.json`.

**When scans run** (`shell/Scanner.qml`): at start; after windows close (`shell/Scanner.qml:windowClosed`, 2 s after the last, at most every 10 s); every 5 min; after a change of `sources`, of own games, or a finished art download (wiring in `shell/shell.qml`). A trigger during a scan causes one more. A scan is stopped after 60 s. `gamesnack refresh` runs `scan.sh` itself.
The 10 s wait is clamped, because the clock may be set back (commit `9822c66`); do not compare `Date.now()` times without a clamp.

`shell/Library.qml:apply` validates each entry again, skips bad or repeated ones, and keeps the last list if the file is not a JSON array.

## Add a launcher

1. `backend/adapters/NAME.sh`: found by glob. `NAME` must match `[a-z][a-z0-9_-]*`: `sources` cannot name other characters, and `manual.sh art` refuses an id that does not start with a letter. Read the launcher's files only; print `[]` if it is not installed.
2. `shell/Session.qml:sourceNames`: the display name. Its order is the order of the category bar, and only its keys get a switch on the "Launchers" settings page (`shell/ui/PaneLaunchers.qml`).
3. If a Steam shortcut can start its games: a URL pattern in `backend/adapters/shortcuts.sh:starts`, and `aliases` in your adapter.
4. `install.sh`: an `optional` line for a tool it needs, as for `sqlite3`, and that tool in the tables of `docs/install.md` and `docs/development.md`.
5. Tests: `tests/launchers/NAME.test.sh`; unset your override variable in `tests/backend/lib.sh`.
6. User docs: `docs/library.md`, the `sources` row in `docs/settings.md`, the `sources` bullet in `docs/layer.md`, `README.md`.

`settings.sh` and `Settings.qml` accept any well-formed name and need no change. Note that [online artwork](online-artwork.md) sends the titles of every source except Steam appid entries.

## Using it

`gamesnack refresh`, or `backend/scan.sh --stdout` to see the result without writing. `GAMESNACK_ADAPTERS_DIR` points at other adapters.

Tests: `tests/backend/{scan,sources,network,art}.test.sh`, `tests/shell/scan.test.sh`, `tests/ui/library.test.sh`, `tests/launchers/scan.test.sh`, `tests/manual/{scan,duplicates}.test.sh`.

## Related links

- [Steam](steam.md), [non-Steam shortcuts](non-steam-shortcuts.md), [Lutris](lutris.md), [Heroic](heroic.md), [own games](own-games.md)
- [Launching](launching.md)
- [docs/layer.md: scanning and launching](../../../docs/layer.md#the-library-scanning-and-launching)
