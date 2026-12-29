# Using GameSnack

[Back to the front page](../README.md)

This page describes GameSnack on niri and on Mango, and says where the two
differ. On other compositors only the basics work for now: see
[Compositors](install.md#compositors), also for [what differs on
Mango](install.md#mango). Where it says workspace, on Mango that is a tag.

Click a cover or the play button, or press Enter in navigation mode. Each game
is started by your systemd user manager in a unit of its own
(`app-gamesnack-...`), so it keeps running when GameSnack is restarted or closed.
A second click within 15 s does not start the same game again, as long as no new
window has opened since.

A game gets the environment of GameSnack, which as a service is that of the
systemd user manager, and starts in your home directory. See
[what games get](install.md#what-games-get).

The categories above the covers are All, Favorites, Recent (the 20 played last)
and one for each source; your own games are under "Your games". Search shows the
games, of any category, whose title has all the words you type; case, accents
and apostrophes do not count. The details of a game show its source, when it was
last played, the playtime and how often GameSnack started it, with buttons for
favorite and hide.

## Mouse

Hovering a cover or turning the wheel over the row browses. Click a
category, or turn the wheel over the categories. The magnifier opens the search,
"i" opens the details, the gear opens the [settings](settings.md), and after hiding
a game a message offers Undo. Clicks beside the covers and controls go through to
the desktop.

## Putting it away

The arrow beside the gear slides GameSnack out to the right and leaves your
wallpaper with a thin grey bar at the right edge of the screen. Click the bar to
bring it back. While it is away, clicks and keys go to the desktop and the
gamepad is ignored, and it stays away after a restart or a new login.

A hotkey does the same, from anywhere: set it under [Hotkeys](#hotkeys).
`gamesnack hide`, `show` and `toggle` are the commands for it. `gamesnack nav on`
and `gamesnack settings` bring GameSnack back first. A game which is starting
goes on starting.

## Hotkeys

On the settings page, under **Behavior**, three actions can have a key which
works everywhere: **Show or hide GameSnack**, **Keyboard navigation** (on and
off) and **Open the settings**. Choose **Set** and press the keys together;
Escape cancels. **Remove** (or Delete on the row) takes a hotkey away.

- Use Super, Ctrl or Alt together with a key, or an F key. The keys are taken as
  they are on your keyboard: the umlauts, the sharp s and the keypad work too.
  A key with Shift is kept as that key plus Shift, so Shift and comma reads
  "Shift+," and not ";".
- A combination which the compositor or another program already has never reaches
  GameSnack: **if nothing happens, the combination is taken**. One which the
  compositor's config binds is refused with the name of what it does.

Only the compositor can have such keys, so GameSnack writes them into its config.

On **niri**:

- The binds are in `~/.config/niri/gamesnack.kdl`, a file of GameSnack's own which
  is written anew at every change.
- niri reads it because of one line, `include "gamesnack.kdl"`, at the top of
  `~/.config/niri/config.kdl`. It is added only when you set your first hotkey
  and confirm it on the page. A copy of the config as it was is kept beside it
  (`config.kdl.gamesnack-backup`), and niri checks the new one before it takes
  the old one's place. Nothing else in your config is ever changed. Your own key
  bindings come after that line, so they win.
- `XDG_CONFIG_HOME` and `NIRI_CONFIG` are respected. A config which is a link is
  written through to its target; one which is not writable is left alone, and
  the page says which line to add.

On **Mango**:

- The binds are in `gamesnack.conf` beside Mango's config, which is
  `~/.config/mango/config.conf` or the file Mango was started with (`-c`).
- The line `source=./gamesnack.conf` goes at the **end** of the config, after the
  same question, with the same kind of copy (`config.conf.gamesnack-backup`).
  At the end, because Mango takes the earlier of two binds: yours win. A bind
  which you add below that line loses to GameSnack's, and the page says so.
- Mango has no full check of a config: it passes over a line it cannot read.
  GameSnack has `mango -p` read the config together with the new file, and
  refuses if there is anything against that file. Mistakes elsewhere in your
  config do not stand in the way.
- Without a config of your own (Mango then uses `/etc/mango/config.conf`) nothing
  is written: copy that one to `~/.config/mango` first. A config in TOML is not
  written to either.
- Ctrl+Alt+F1 to F12 are refused: Mango switches terminals with them. So is
  setting hotkeys when GameSnack's own path holds a quote, a comma, `$` or a
  backslash, which a Mango bind cannot take.
- Mango reads the changed files by itself; with `auto_reload_config=0` GameSnack
  tells it to.

With another compositor the page shows the commands to bind by hand.

## Navigation mode

Navigation mode gives GameSnack the keyboard. `gamesnack nav` switches it,
and if the focus is on another monitor, moves it to GameSnack's first (on niri
the pointer goes along).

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
| Ctrl+F, `/` | search |
| `S`, Ctrl+, | open the [settings](settings.md); in the search field only Ctrl+, |
| Shift+Left, Right | in Favorites: move the game |

In the search field, letters and `/` are typed as text, Ctrl+F does nothing and
Ctrl+Z undoes typing. Leaving navigation mode clears the search.

Hidden games are listed under "Hidden games" in the [settings](settings.md), where
they can be shown again.

Navigation mode also turns on by itself (setting `autoNavigation`, on by
default) when GameSnack's monitor is the focused one and shows no window. It
never pulls the focus over from another monitor. It ends when a window opens or
you go elsewhere (an open [settings page](settings.md) stays where it is). After
`nav off` or Escape it stays off until you have left that empty desktop, or ask
for it again.

## Commands

| Command | What it does |
|---|---|
| `gamesnack run` | runs GameSnack in the foreground; one per Wayland session |
| `gamesnack nav [on\|off\|toggle]` | switches navigation mode (default: toggle) |
| `gamesnack hide`, `show`, `toggle` | [puts GameSnack away](#putting-it-away), brings it back, or one or the other |
| `gamesnack settings` | opens the [settings page](settings.md) |
| `gamesnack status` | prints the state of the running GameSnack as JSON, with its `category`, `search` and `hidden` |
| `gamesnack refresh` | scans the library now |
| `gamesnack add`, `edit`, `remove` | [your own games](library.md#your-own-games) |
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
| Start | open, close the [settings](settings.md) |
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
