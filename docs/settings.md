# Settings

[Back to the front page](../README.md)

Open the settings page with the gear beside the categories, `S` or Ctrl+, in
navigation mode, Start on a gamepad, or `gamesnack settings`. It is drawn on the
desktop, never as a window. There you

- choose the monitor (GameSnack asks to keep it, and goes back after 15 s if you
  don't),
- choose the cover size, how much of your wallpaper shows, and animations,
- choose whether controls work on an empty desktop, and which launchers are
  listed,
- bring back hidden games, set up [online pictures](library.md#online-artwork), add
  [your own games](library.md#your-own-games) and change the gamepad's buttons.

The arrows move and change values, Enter chooses, Delete resets the focused
setting. Escape or B goes back and closes the page. Typing needs a keyboard
(Ctrl+V pastes).

![The settings page, open at Display](images/settings.webp)

## The settings file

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
| `buttons` | see [Controller](usage.md#controller) | what the gamepad's buttons do: `{"x": "favorite"}` |
| `steamGridDbKey` | none | your API key for [online artwork](library.md#online-artwork) |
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
