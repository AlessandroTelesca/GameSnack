# Installing

[Back to the front page](../README.md)

## Requirements

Required: a compositor (below), Quickshell 0.2.1 (`qs`), systemd 254 or later,
bash, jq, `flock` and `setpriv` (util-linux), coreutils, `find`, `awk` and
`cmp`. `setsid` (util-linux), which `install.sh` does not check for, is used only
to start games where there is [no systemd user manager](#what-games-get).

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

## Compositors

GameSnack is made for niri (tested with 26.04) and for Mango (mangowm, tested
with 0.19.19, [headless only](#mango)). Elsewhere it offers only the basics for
now.

| | niri | Mango | other wlroots compositors |
|---|---|---|---|
| The desktop layer, the mouse, starting games | yes | yes | yes |
| Keyboard with `gamesnack nav` | yes | yes | yes, if the compositor gives the keys to a new surface on the bottom layer |
| `nav` moves the focus to GameSnack's monitor first, and back | yes | yes | no |
| Navigation mode on an empty desktop, by itself | yes | yes | no |
| Gamepad | yes | yes | no |
| Hotkeys from the settings page | yes | yes | no: bind the commands yourself |
| Starts by itself at login | yes | yes, [see below](#mango) | no |

GNOME and KDE are not supported, nor is Hyprland.

On the others, the basics have been tested with GameSnack told nothing of the
niri it ran in. No other compositor has been tried. To start GameSnack under one,
have the compositor run `gamesnack run` at its own start.

### Mango

**Mango has been tested without a screen**: headless, with one and two monitors,
a virtual keyboard and pointer, a stand-in for the gamepad's helper, and test
programs in place of launchers. It has not been tried on a real screen, with a
real gamepad or with your launcher, panel or lock screen. Only 0.19.19 was
tried. By its source it takes 0.17.0 or later (`mmsg watch` came with 0.14.0,
the list of layer surfaces with 0.17.0). `mmsg` must be on the `PATH`.

What differs from niri:

- The desktop is what the monitor shows of its tags. It is empty without a
  visible window: minimized and scratchpad windows do not count, the overview
  never counts as empty.
- Mango does not give the keyboard back to GameSnack when a launcher or another
  such surface has closed. On an empty desktop GameSnack fetches it, a moment
  later, by mapping its key surface anew. It does not while something above the
  bottom layer is there which was not there while it had the keys, so a launcher
  which lets go of the keyboard and stays open keeps GameSnack waiting until it
  closes, you switch tags or you click GameSnack.
- The other way round: a panel or notification which is always there and takes
  the keyboard when clicked loses it to GameSnack again on an empty desktop.
  And if navigation mode turns itself on while a launcher is already open which
  does not insist on the keyboard, GameSnack takes it.
- Mango takes the keys for a moment whenever it reads its config again. They
  come back on an empty desktop, and on the settings page after a hotkey;
  navigation mode asked for over a window ends.
- Of a combination bound twice, Mango takes the earlier bind, not the later. See
  [Hotkeys](usage.md#hotkeys).

**Starting at login.** The service starts with `graphical-session.target`. By its
source, Mango, when it runs with a D-Bus session, gives its variables to
systemd and starts `mango-session.target`, which brings that target up (its
`meson install` puts the unit in place; check that your package has it). The
tests run Mango without D-Bus, so **this has not been tried**. If GameSnack does
not start at login, look at `systemctl --user status mango-session.target`, or
add this line to Mango's config, with the path that `install.sh` prints:

```
exec_once=systemctl --user restart gamesnack
```

## Install

```sh
./install.sh --now
```

Run it from your checkout, as your own user, never as root. The program stays in
the checkout; the script links `~/.local/bin/gamesnack` to it, builds the native
programs into `build/`, and writes and enables the systemd user unit
`gamesnack.service`. It installs no packages, does not touch the configuration
of niri, Mango or DMS, and does not overwrite files it did not create. Without
`--now` GameSnack starts at your next login. `--dry-run` shows what would be
done.
What it says at the end fits the compositor it is run under.

GameSnack is shown on one output only, `DP-2` by default. If your monitor has
another name, set `output` in the
[settings file](settings.md#the-settings-file): until then nothing is shown, so
the settings page cannot be opened. `niri msg outputs` lists the names, in
parentheses; on Mango, `mmsg get all-monitors` does. From the checkout, with
yours in place of `HDMI-A-1`:

```sh
echo '{"output": "HDMI-A-1"}' | backend/settings.sh set
```

The unit starts with the graphical session under niri and Mango only: under
another desktop it is skipped without an error. After a crash it is
restarted, at most 5 times a minute. While a `gamesnack run` of your own is open
in the session, the service is not started.

## Update

`git pull`, then `./install.sh --now`. Do the same after moving the checkout
(delete `build/` there first).

## Uninstall

`./install.sh --uninstall` stops and removes the service and the link. Your
settings, data and cache are kept, and their paths are printed.

[Hotkeys](usage.md#hotkeys) set on the settings page are removed. If niri's
config includes `gamesnack.kdl`, the file stays, empty of binds, because niri
refuses a config which includes a missing file. To get rid of it, delete the
line `include "gamesnack.kdl"` first, then the file. The same holds for Mango,
with `gamesnack.conf` and the line `source=./gamesnack.conf`.

## Keys for GameSnack

Set them on the settings page, under Behavior: see [Hotkeys](usage.md#hotkeys).
By hand, a key that switches keyboard navigation is:

```kdl
binds {
    Mod+G { spawn "gamesnack" "nav"; }
}
```

In Mango's config:

```
bind=SUPER,g,spawn,gamesnack nav
```

If niri or Mango does not find `gamesnack` (its `PATH` lacks `~/.local/bin`),
use the full path that `install.sh` prints.

## What games get

GameSnack has the user's systemd start each game, in a transient unit
`app-gamesnack-<id>-<time>-<number>.service` in `app.slice`. The game gets
GameSnack's environment. For the service that is systemd's user environment
(`systemctl --user show-environment`); for a `gamesnack run` of your own, that of
your terminal.

Variables set only in the `environment {}` block of niri's configuration do not
reach games. Put those a game needs into a file such as
`~/.config/environment.d/games.conf` (`NAME=value`, see `man environment.d`),
which applies from the next login.

Without a systemd user manager to talk to, a game is started with `setsid`, in a
session of its own, and the log says so.

## Logs and troubleshooting

```sh
journalctl --user -u gamesnack
systemctl --user status gamesnack
```

What a game prints is in the journal of its unit, whose name GameSnack's log
gives:

```sh
journalctl --user -u 'app-gamesnack-*'
systemctl --user list-units 'app-gamesnack-*'
```

If the service gave up after repeated failures, fix the cause, then run
`systemctl --user reset-failed gamesnack` and
`systemctl --user restart gamesnack`.
