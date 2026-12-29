# Library

[Back to the front page](../README.md)

GameSnack scans your installed games when it starts, about 2 s after a window
closes (for this reason at most every 10 s), every 5 minutes, and after you
change your games or launchers on the settings page. To scan at once, run
`gamesnack refresh` (works whether or not GameSnack is running; exit status 0
ok, 1 no library could be produced, 75 another scan is running). The result is
`~/.cache/gamesnack/library.json`, which is safe to delete.

- **Steam:** libraries on drives that are not mounted are skipped with a
  warning. One installation is read; games are started with the `steam` command.
- **Lutris and Heroic:** installed games only.
- **Non-Steam shortcuts:** those of the last used Steam account, hidden ones
  left out, always started through Steam, with art from the account's
  `config/grid`. They need the native build.

## Your own games

Add, edit and remove them on the [settings page](settings.md), under "Your games":
pick an installed app, or type a name and the command that starts it. Put quotes
around words that contain spaces; pipes and variables don't work. Removing only
takes the entry out of GameSnack; the game stays installed.

To change the pictures of a game from Steam or another launcher, select it on the
shelf, open the settings, "Your games", "Pictures for …". Removing yours brings
the original back.

The same works on the command line:

```sh
gamesnack add --title "My Game" --cover ~/Pictures/cover.png -- /path/to/game --fullscreen
```

This adds any program; emulated games are added this way, with the emulator and
ROM as the command. The command is run as given, without a shell. A relative path
of the program is saved as a full one, but other arguments are not changed, so
give file names there in full. A program named without a path is looked up in
GameSnack's `PATH`, which as a service is that of the systemd user manager.

An installed application is added by its desktop id or `.desktop` file. Its name
and, if it is a large enough image file, its icon become title and cover unless
you give your own:

```sh
gamesnack add --desktop org.example.Game
```

- `gamesnack list` shows the ids of your own games, which `edit ID` and
  `remove ID` take.
- `gamesnack art steam:730 cover FILE` replaces a picture (`cover`, `hero` or
  `logo`) of any game; `--clear` instead of `FILE` undoes it. The ids of all
  games:

  ```sh
  jq -r '.[] | "\(.id)\t\(.title)"' ~/.cache/gamesnack/library.json
  ```

- Pictures (PNG, JPEG or WebP, up to 30 MiB) are copied, so the original can be
  moved.
- A Steam "non-Steam game" that only starts a Lutris or Heroic game is shown
  once, as the launcher's entry, with the Steam artwork filling what the
  launcher lacks.

These commands scan the library again after a change. Everything is kept in
`~/.local/share/gamesnack/games.json`. If it is damaged, GameSnack leaves it
untouched; the commands above then keep a copy beside it and ask you to repair
or delete it. With `--json`, each of these commands prints one line of JSON.

## Online artwork

Games without a cover, hero or logo can get one from
[SteamGridDB](https://www.steamgriddb.com/). This is off until you add your API
key (from your SteamGridDB preferences page), on the [settings page](settings.md)
under "Online pictures", or in the [settings file](settings.md#the-settings-file):

```json
{ "steamGridDbKey": "..." }
```

Switch it off there, or with `"onlineArtwork": false`. Art already downloaded
stays in use. Pictures from your launchers, or set by you, come first.

While GameSnack runs, it downloads what is missing after a library scan: at
most once an hour, sooner when there are new games, the settings have changed or
games are left over (one run handles up to 50). The art then appears by itself.

To download at once, run this from the checkout, then `gamesnack refresh`:

```sh
backend/artwork.sh fetch
```

The art is stored in `~/.local/share/gamesnack/artwork/steamgriddb/` (see
[Files](#files)).

**Privacy:** without a key, or switched off, nothing is sent. Otherwise
SteamGridDB receives your key and, for each game lacking art that you have not
hidden, its Steam appid, or for other games its title, followed by SteamGridDB's
own id for the match. Images are downloaded from SteamGridDB's image servers
without the key. As with any web request, they see your IP address; the
User-Agent is just `gamesnack`.

Nothing is sent about hidden games. Art downloaded before you hid a game stays in
use. If `~/.local/share/gamesnack/state.json`, which lists them, cannot be read,
nothing is sent at all. Showing a hidden game again makes its missing art due at
once.

The settings page keeps the settings file readable by you alone; if you write it
yourself, run `chmod 600` on it.

## Files

| File | What it holds | Written by |
|---|---|---|
| `~/.config/gamesnack/settings.json` | [settings](settings.md#the-settings-file) | you, and the settings page |
| `~/.local/share/gamesnack/state.json` | favorites, hidden games, order of the favorites, launches from GameSnack, whether it is put away | the running GameSnack |
| `~/.local/share/gamesnack/games.json` | [your own games](#your-own-games) and pictures set by hand | `gamesnack add`, `edit`, `remove`, `art`, and the settings page |
| `~/.local/share/gamesnack/artwork/` | copies of your pictures, downloaded art | those commands, the settings page, the artwork download |
| `~/.cache/gamesnack/library.json` | the scanned library; safe to delete | the scan |

`XDG_CONFIG_HOME`, `XDG_DATA_HOME` and `XDG_CACHE_HOME` move these, if set.
