# Lutris - installed games from Lutris' database

`backend/adapters/lutris.sh` reads `pga.db` and cover art. Entries are `lutris:<number>`.

## How it works

- No `pga.db` means `[]`. A database that cannot be read, or has no `games` table, fails the adapter. This includes a missing `sqlite3`.
- **WAL databases are copied**, with their `-wal` file, and the copy is read. *Why:* reading a WAL database creates or updates the files next to it, even with `mode=ro`. The copy is tried up to three times while Lutris keeps writing. A rollback-journal database is read in place, read-only. Do not query the original directly.
- All columns are selected, because they differ between Lutris versions.
- Left out: not installed; hidden (category `.hidden`, or the older `hidden` column); runner `steam` (reason not recorded, commit `5d4312c`).
- A game without a name takes its slug; without both it is skipped.
- `playtime` is hours in the database, minutes in the library.
- Cover: `coverart/<slug>.{jpg,png}` under the data directory, then the cache. No hero or logo, because the banners are small and wide.
- Launch is `lutris lutris:rungameid/<id>`, by number, because a slug can belong to several entries. `lutris:slug/<slug>` is the entry's alias for [duplicate removal](scanning.md).

## Using it

`GAMESNACK_LUTRIS_DATA` names the directory that holds `pga.db`.

Tests: `tests/launchers/lutris.test.sh`, `tests/launchers/scan.test.sh`.

## Related links

- [Scanning](scanning.md), [non-Steam shortcuts](non-steam-shortcuts.md), [launching](launching.md)
