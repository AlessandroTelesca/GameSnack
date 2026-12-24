# GameSnack

A console-style game library on your desktop. It is drawn on the Wayland bottom
layer, under all windows, by its own Quickshell process on niri. The wallpaper
shows through. It is not a window, so it appears in no taskbar and no window
list.

## Status

Early development.

- Works: Steam, Lutris, Heroic and non-Steam games, games and pictures you add
  yourself, launching, keyboard navigation, starting at login, categories,
  search, favorites, game details and hiding games, automatic artwork, the
  settings page, putting GameSnack away.
- Works, but tested with simulated input only: gamepads.

## Requirements

Required: niri (tested with 26.04), Quickshell 0.2.1 (`qs`), systemd, bash, jq,
`flock` and `setpriv` (util-linux), coreutils, `find`, `awk` and `cmp`.

Optional:

| Package or tool | Without it |
|---|---|
| `sqlite3` | no Lutris games |
| a C compiler, meson (1.1 or later) and ninja | no non-Steam games, no controller |
| SDL3 development files (`SDL3-devel` on Fedora) | no controller |
| `curl` | no online artwork |
| `qt6-qtimageformats` | WebP artwork is not shown |
| `gio` (glib2) | games added with `--desktop` do not start |

`install.sh` builds the native programs. After installing what was missing, run
it again.

## Install

```sh
./install.sh --now
```

Run it from your checkout, as your own user, never as root. The program stays in
the checkout; the script links `~/.local/bin/gamesnack` to it, builds the native
programs into `build/`, and writes and enables the systemd user unit
`gamesnack.service`. It installs no packages, does not touch the configuration
of niri or DMS, and does not overwrite files it did not create. Without `--now`
GameSnack starts at your next niri login. `--dry-run` shows what would be done.

GameSnack is shown on one output only, `DP-2` by default. If your monitor has
another name, set `output` in the [settings file](#the-settings-file): until
then nothing is shown, so the settings page cannot be opened.

The unit starts with the graphical session under niri only. After a crash it is
restarted, at most 5 times a minute. While a `gamesnack run` of your own is open
in the session, the service is not started.

**Update:** `git pull`, then `./install.sh --now`. Do the same after moving the
checkout (delete `build/` there first).

**Uninstall:** `./install.sh --uninstall` stops and removes the service and the
link. Your settings, data and cache are kept, and their paths are printed.

For a key that switches keyboard navigation, add this to niri's config yourself:

```kdl
binds {
    Mod+G { spawn "gamesnack" "nav"; }
}
```

If niri does not find `gamesnack` (its `PATH` lacks `~/.local/bin`), use the
full path that `install.sh` prints.

## Use

Click a cover or the play button, or press Enter in navigation mode. Games are
started by niri, so they keep running when GameSnack is restarted. A second
click within 15 s does not start the same game again, as long as no new window
has opened since.

The categories above the covers are All, Favorites, Recent (the 20 played last)
and one for each source; your own games are under "Your games". Search shows the
games, of any category, whose title has all the words you type; case, accents
and apostrophes do not count. The details of a game show its source, when it was
last played, the playtime and how often GameSnack started it, with buttons for
favorite and hide.

**Mouse:** hovering a cover or turning the wheel over the row browses. Click a
category, or turn the wheel over the categories. The magnifier opens the search,
"i" opens the details, the gear opens the [settings](#settings), and after hiding
a game a message offers Undo. Clicks beside the covers and controls go through to
the desktop.

### Putting it away

The arrow beside the gear slides GameSnack out to the right and leaves your
wallpaper with a thin grey bar at the right edge of the screen. Click the bar to
bring it back. While it is away, clicks and keys go to the desktop and the
gamepad is ignored, and it stays away after a restart or a new login.

`gamesnack hide`, `show` and `toggle` do the same, for a key in niri's config:

```kdl
binds {
    Mod+Shift+G { spawn "gamesnack" "toggle"; }
}
```

`gamesnack nav on` and `gamesnack settings` bring it back first. A game which is
starting goes on starting.

**Navigation mode** gives GameSnack the keyboard. `gamesnack nav` switches it,
and if the focus is on another monitor, moves it to GameSnack's first (the
pointer goes along).

| Key | Does |
|---|---|
| Left, Right | previous, next game; in the search field: move the cursor |
| Up, Down | previous, next category; in the search field: choose among the results |
| Home, End | first, last game; in the search field: start, end of the text |
| Page Up, Page Down | a row back, on |
| Enter | play; in the search field: close it and keep the results |
| Escape | close the search field, the details or the results, one at a time; then leave navigation mode |
| `F` | favorite on, off |
| `I` | open, close the details |
| `H` | hide the game, only while the details are open |
| `U`, Ctrl+Z | bring back the game hidden last, for 20 s |
| `/` | search |
| `S`, Ctrl+, | open the [settings](#settings); in the search field only Ctrl+, |
| Shift+Left, Right | in Favorites: move the game |

In the search field, letters and `/` are typed as text, and Ctrl+Z undoes
typing. Leaving navigation mode clears the search.

Hidden games are listed under "Hidden games" in the [settings](#settings), where
they can be shown again.

Navigation mode also turns on by itself (setting `autoNavigation`, on by
default) when GameSnack's monitor is the focused one and shows no window. It
never pulls the focus over from another monitor. It ends when a window opens or
you go elsewhere. After `nav off` or Escape it stays off until you have left that
empty desktop, or ask for it again.

| Command | What it does |
|---|---|
| `gamesnack run` | runs GameSnack in the foreground; one per Wayland session |
| `gamesnack nav [on\|off\|toggle]` | switches navigation mode (default: toggle) |
| `gamesnack hide`, `show`, `toggle` | [puts GameSnack away](#putting-it-away), brings it back, or one or the other |
| `gamesnack settings` | opens the [settings page](#settings) |
| `gamesnack status` | prints the state of the running GameSnack as JSON, with its `category`, `search` and `hidden` |
| `gamesnack refresh` | scans the library now |
| `gamesnack add`, `edit`, `remove` | [your own games](#your-own-games) |
| `gamesnack art` | sets or clears a picture of any game |
| `gamesnack list` | lists added games and pictures set by hand |
| `gamesnack help`, `version` | |

`nav`, `settings`, `status`, `hide`, `show` and `toggle` reach the GameSnack
started from the same checkout in the current Wayland session; without one they
say so and exit with status 1.

## Controller

With `build/gamesnack-pad` built (needs SDL3), a gamepad drives GameSnack in
navigation mode, while the desktop has the focus.

| Button | Does |
|---|---|
| D-pad, left stick: left, right | previous, next game |
| D-pad, left stick: up, down | previous, next category |
| LB, RB | previous, next category |
| A | play |
| B | close what is open, like Escape |
| X | open, close the details |
| Y | favorite on, off |
| Start | open, close the [settings](#settings) |
| Guide | turn navigation mode on |

While the search field is open, the directions choose among the results, and X,
Y, LB and RB do nothing. The pad cannot open the search or hide a game. If
navigation mode turned on by itself, B with nothing open does nothing.

Guide or Start brings navigation mode back after Escape or `nav off`, also from
another monitor which shows no window; the focus then moves to GameSnack. Start
opens the settings as well. While a game or any window has the focus, or the
screen is locked, GameSnack ignores the pad.

On the settings page the d-pad and left stick move and change values, A chooses,
B goes back, X resets the focused setting and LB, RB change the section.

These are the defaults. In the settings, under Controller, choose what you want
to change, such as Favorite, then press the button that should do it. If that
button already did something else, the two swap. The d-pad and left stick can't
be changed. "Reset all buttons" restores the defaults.

- A, B, X and Y are the buttons with these labels. On a pad with other labels
  (PlayStation) they are the bottom, right, left and top one.
- Steering wheels, flight sticks and the like are not used.
- GameSnack only reads the pad, so Steam and others may react to the same
  buttons.
- A game on another monitor which reads the pad without having the focus reacts
  together with GameSnack, if GameSnack's empty desktop is the focused one.
- Using the pad does not count as activity for niri: the screen may blank or
  lock while you browse.
- So far this has been tested with simulated input only, not with a real
  gamepad.

## Settings

Open the settings page with the gear beside the categories, `S` or Ctrl+, in
navigation mode, Start on a gamepad, or `gamesnack settings`. It is drawn on the
desktop, never as a window. There you

- choose the monitor (GameSnack asks to keep it, and goes back after 15 s if you
  don't),
- choose the cover size, how much of your wallpaper shows, and animations,
- choose whether controls work on an empty desktop, and which launchers are
  listed,
- bring back hidden games, set up [online pictures](#online-artwork), add
  [your own games](#your-own-games) and change the gamepad's buttons.

The arrows move and change values, Enter chooses, Delete resets the focused
setting. Escape or B goes back and closes the page. Typing needs a keyboard
(Ctrl+V pastes).

### The settings file

`~/.config/gamesnack/settings.json`, or under `$XDG_CONFIG_HOME`. The file is
optional. The settings page writes it through `backend/settings.sh`, which keeps
keys it does not know and leaves the file readable by you alone (0600).

```json
{ "output": "DP-2", "cardSize": 1.1, "sources": { "heroic": false } }
```

| Key | Default | Meaning |
|---|---|---|
| `output` | `"DP-2"` | the output to show on (see `niri msg outputs`); while it is not connected, nothing is shown |
| `autoNavigation` | `true` | navigation mode turns on by itself on the empty desktop |
| `cardSize` | `1` | size of the covers, from `0.8` to `1.3` |
| `backdrop` | `0.5` | how much the pictures cover the wallpaper, from `0` (only the wallpaper) over `0.5` (the large picture fades into the wallpaper) to `1` (only the game's picture); the page shows the reverse, the share of wallpaper |
| `animations` | `true` | `false`: nothing moves or fades |
| `sources` | all on | launchers to leave out: `{"heroic": false}`; the names are `steam`, `heroic`, `lutris`, `shortcuts` (non-Steam games) and `manual` (your games) |
| `buttons` | see [Controller](#controller) | what the gamepad's buttons do: `{"x": "favorite"}` |
| `steamGridDbKey` | none | your API key for [online artwork](#online-artwork) |
| `onlineArtwork` | `true` | `false` switches online artwork off |

In `buttons`, the buttons are `a`, `b`, `x`, `y`, `lb`, `rb`, `start`, `guide`
and `back` (Select), and the actions `accept`, `back`, `details`, `favorite`,
`previousCategory`, `nextCategory`, `settings`, `nav` and `""` (nothing). The
d-pad is fixed, and `accept`, `back` and `settings` must each keep a button.

Changes apply without a restart. A value that is not valid is ignored, with a
line in the log; the others still apply. A bad entry makes the whole of `sources`
or `buttons` ignored, and a wrong `onlineArtwork` counts as `false`. If the file
cannot be parsed, everything uses its default, no artwork is downloaded
automatically and the page saves nothing.

From a script, the safe way to change the file is, from the checkout:

```sh
echo '{"cardSize": 1.1}' | backend/settings.sh set
```

It refuses bad values and never overwrites a file it cannot parse. `null` as a
value removes a key.

## Library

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

Add, edit and remove them on the [settings page](#settings), under "Your games":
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
niri's `PATH`.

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
key (from your SteamGridDB preferences page), on the [settings page](#settings)
under "Online pictures", or in the [settings file](#the-settings-file):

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
| `~/.config/gamesnack/settings.json` | [settings](#the-settings-file) | you, and the settings page |
| `~/.local/share/gamesnack/state.json` | favorites, hidden games, order of the favorites, launches from GameSnack, whether it is put away | the running GameSnack |
| `~/.local/share/gamesnack/games.json` | [your own games](#your-own-games) and pictures set by hand | `gamesnack add`, `edit`, `remove`, `art`, and the settings page |
| `~/.local/share/gamesnack/artwork/` | copies of your pictures, downloaded art | those commands, the settings page, the artwork download |
| `~/.cache/gamesnack/library.json` | the scanned library; safe to delete | the scan |

`XDG_CONFIG_HOME`, `XDG_DATA_HOME` and `XDG_CACHE_HOME` move these, if set.

## Logs and troubleshooting

```sh
journalctl --user -u gamesnack
systemctl --user status gamesnack
```

If the service gave up after repeated failures, fix the cause, then run
`systemctl --user reset-failed gamesnack` and
`systemctl --user restart gamesnack`.

## Tests

```sh
tests/run.sh          # all tests
tests/run.sh cli      # only test files whose path contains "cli"
```

A test file whose tools are missing is reported as `SKIP`.

| Tests | Need |
|---|---|
| with nested niri windows | a Wayland session, niri, `qs`, `ccorral`; most also `wtype`, some `pgrep`, `prlimit` or `gcc` |
| clicking in those windows | `gcc`, `wayland-scanner`, `pkg-config`, the wayland-client headers |
| building the native programs | a C compiler, meson and ninja |
| the controller helper | a C compiler, `pkg-config`, SDL3 development files |
| Lutris | `sqlite3` |
| moving to another monitor | `sway`, `qs`, `grim`, `gcc`, `wayland-scanner`, `pkg-config`, the wayland-client headers; opens no window in your session |
| left alone (takes over a minute) | as for the nested niri windows; a virtual gamepad if SDL3 development files are present |

Do not use the nested windows while they run.

## Nested test session

Runs a command inside a throwaway niri, shown as a window in your current
Wayland session, using `tests/nested/config.kdl`:

```sh
tests/nested/nested.sh -- niri msg outputs
```

The script waits for the nested niri, points `WAYLAND_DISPLAY` and
`NIRI_SOCKET` at it, runs the command, stops niri and returns the command's
exit code. It needs `ccorral` (a launcher that runs processes in the
`claude.slice` cgroup) on `PATH`. The D-Bus session and `systemctl --user` are
still those of your real session.

Details of the surfaces, keys, focus, gamepads, scanning, launching and state:
[docs/layer.md](docs/layer.md).
