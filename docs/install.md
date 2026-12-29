# Installing

[Back to the front page](../README.md)

## Requirements

Required: a compositor (below), Quickshell 0.2.1 (`qs`), systemd 254 or later,
bash, jq, `flock`, `setpriv` and `setsid` (util-linux), coreutils, `find`,
`awk` and `cmp`.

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

GameSnack is made for niri (tested with 26.04). Elsewhere it offers only the
basics for now.

| | niri | Mango and other wlroots compositors |
|---|---|---|
| The desktop layer, the mouse, starting games | yes | yes |
| Keyboard with `gamesnack nav` | yes | yes, if the compositor gives the keys to a new surface on the bottom layer |
| `nav` moves the focus to GameSnack's monitor first, and back | yes | no |
| Navigation mode on an empty desktop, by itself | yes | no |
| Gamepad | yes | no |
| Hotkeys from the settings page | yes | no: bind the commands yourself |
| Starts by itself at login | yes | Mango only |

GNOME and KDE are not supported, nor is Hyprland.

The basics have been tested with GameSnack told nothing of the niri it ran in,
and drawing and `gamesnack nav` have been tried on Mango 0.19.19. Other
compositors have not been tried. Mango's start at login rests on what its source
says and has not been tried either. The switch "Controls work on an empty
desktop" has no effect outside niri.

To start it under a compositor which the service does not start under, have the
compositor run `gamesnack run` at its own start.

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
What it says at the end fits the compositor it is run under.

GameSnack is shown on one output only, `DP-2` by default. If your monitor has
another name, set `output` in the
[settings file](settings.md#the-settings-file): until then nothing is shown, so
the settings page cannot be opened. `niri msg outputs` lists the names, in
parentheses. From the checkout, with yours in place of `HDMI-A-1`:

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
line `include "gamesnack.kdl"` first, then the file.

## Keys for GameSnack

Set them on the settings page, under Behavior: see [Hotkeys](usage.md#hotkeys).
By hand, a key that switches keyboard navigation is:

```kdl
binds {
    Mod+G { spawn "gamesnack" "nav"; }
}
```

If niri does not find `gamesnack` (its `PATH` lacks `~/.local/bin`), use the
full path that `install.sh` prints.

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
