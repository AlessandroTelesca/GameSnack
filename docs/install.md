# Installing

[Back to the front page](../README.md)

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
another name, set `output` in the
[settings file](settings.md#the-settings-file): until then nothing is shown, so
the settings page cannot be opened. `niri msg outputs` lists the names, in
parentheses. From the checkout, with yours in place of `HDMI-A-1`:

```sh
echo '{"output": "HDMI-A-1"}' | backend/settings.sh set
```

The unit starts with the graphical session under niri only. After a crash it is
restarted, at most 5 times a minute. While a `gamesnack run` of your own is open
in the session, the service is not started.

## Update

`git pull`, then `./install.sh --now`. Do the same after moving the checkout
(delete `build/` there first).

## Uninstall

`./install.sh --uninstall` stops and removes the service and the link. Your
settings, data and cache are kept, and their paths are printed.

## A key for navigation mode

For a key that switches keyboard navigation, add this to niri's config yourself:

```kdl
binds {
    Mod+G { spawn "gamesnack" "nav"; }
}
```

If niri does not find `gamesnack` (its `PATH` lacks `~/.local/bin`), use the
full path that `install.sh` prints.

## Logs and troubleshooting

```sh
journalctl --user -u gamesnack
systemctl --user status gamesnack
```

If the service gave up after repeated failures, fix the cause, then run
`systemctl --user reset-failed gamesnack` and
`systemctl --user restart gamesnack`.
