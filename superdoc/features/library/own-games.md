# Own games - games added by hand, and pictures set by hand

"Own games", "manual" and "Your games" are the same thing: entries `manual:<16 hex>` kept in
`~/.local/share/gamesnack/games.json`. The same file holds pictures set by hand for any other game.

## How it works

```
settings page -> shell/OwnGames.qml:run --\
gamesnack add|edit|remove|art (bin/gamesnack:manage) --> backend/manual.sh -> games.json
then a scan -> adapters/manual.sh and scan.sh read it
```

- **Only `backend/manual.sh` writes `games.json`** (format in `backend/lib/games.sh`). Readers use `games_read` and `games_art_present`. One writer per file is the same rule as for `settings.json` (commit `a3cc307`). It locks the data directory and renames the file into place.
- A damaged file is never overwritten: `backend/manual.sh:keep_corrupt` copies it aside once and exits 78, because starting over would drop every game and its art. While it is damaged, `adapters/manual.sh` fails, so the previous entries stay.
- **Commands** (`do_add`, `do_edit`, `do_remove`, `do_list`, `do_art`, `do_desktop`): the command is stored as an argument array and run without a shell. Only a relative path of the program is made absolute.
- **Desktop entries** (`add --desktop`): the command becomes `gio launch FILE`, which follows later changes of the entry. A file path is accepted anywhere, such as a shortcut on the desktop. Unasked, an icon becomes the cover only if it is an image file of at least 256x256; an icon name is not looked up. `desktop FILE_OR_ID` adds nothing and says title, command and icon file, to fill a form.
- **Icon as cover** (`--icon`, `backend/manual.sh:icon_cover`): a file, or a name looked up by `find_icon` (GTK theme, hicolor, pixmaps; the largest, an SVG counting as largest; theme inheritance is not followed). ImageMagick sets it in the middle of a 600x900 ground made of the icon, blurred and darkened; without it the icon is stored as it is. An SVG needs `rsvg-convert` or ImageMagick. *Why:* the shelf crops a cover to 2:3, which cuts the sides off a square icon. *Why in bash:* `Quickshell.iconPath` gives an `image://` URL, not a file.
- **Pictures** (`backend/manual.sh:store_art`): PNG, JPEG or WebP up to 30 MiB, copied to `artwork/manual/` under the hash of the content, so a new image has a new path. Copies no longer named are removed at the end of a run that held the lock.
- For a `manual:` id, `art` changes the game itself; for any other id it writes the `art` map, which [scanning](scanning.md) applies over the adapter's art.
- `shell/OwnGames.qml` runs one job at a time (`run` returns 0 while busy), with `--json`, and keeps unsaved form drafts. It outlives the settings page. Do not log messages of `manual.sh` there, because they may hold what was typed.
- The manual adapter's entries have `lastPlayed` and `playtimeMin` 0: the history of these games is the shell's, see [user state](../shelf/user-state.md).

## Using it

`gamesnack add --title T -- COMMAND`, `add --desktop ID`, `edit ID`, `remove ID`, `list`,
`art ID cover|hero|logo FILE|--clear`, `art ID cover --icon I`, `--icon I` with `add` and `edit`. Exit statuses are in the head of `backend/manual.sh`.
`GAMESNACK_MANUAL_SCRIPT` and `GAMESNACK_MANUAL_LIMIT_MS` are for tests.

Tests: `tests/manual/{commands,desktop,icon,art,store,scan,duplicates}.test.sh`, `tests/shell/games.test.sh`.

## Related links

- [Your games pages](../settings/your-games-pages.md), [CLI](../operations/cli.md)
- [docs/library.md: your own games](../../../docs/library.md#your-own-games)
