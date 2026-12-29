# Settings

[Back to the front page](../README.md)

Open the settings page with the gear beside the categories, `S` or Ctrl+, in
navigation mode, Start on a gamepad, or `gamesnack settings`. It is drawn on the
desktop, never as a window. There you

- choose the monitor (GameSnack asks to keep it, and goes back after 15 s if you
  don't),
- choose the [design](#designs), the [size and position of the
  covers](#size-and-position-of-the-covers), how much of your wallpaper shows,
  and animations; with `modern` also the [light](#the-light-of-modern),
- choose whether controls work on an empty desktop, set
  [hotkeys](usage.md#hotkeys), and choose which launchers are listed,
- bring back hidden games, set up [online pictures](library.md#online-artwork), add
  [your own games](library.md#your-own-games) and change the gamepad's buttons.

The arrows move and change values, Enter chooses, Delete resets the focused
setting. Escape or B goes back and closes the page. Typing needs a keyboard
(Ctrl+V pastes).

The page stays open when you go elsewhere, such as to copy a path or a key from a
browser on another monitor: it only gives up the keyboard, shows no focus and
says `Click to continue`. Everything on it is as you left it. A click on it, or
coming back to the empty desktop (with "Controls work on an empty desktop"),
brings the keys back. It closes with `×`, Escape or B, Start, Ctrl+,, `gamesnack
nav off`, `gamesnack hide`, or when its monitor goes.

![The settings page, open at Display: design, light, the sizes of the covers, outline and position of the cards](images/settings.webp)

## Designs

**DMS**, the default, looks like a part of
[DankMaterialShell](https://github.com/AvengeMedia/DankMaterialShell): its
shapes, and from its files its colours, light or dark, corner radius, font, text
size and see-through panels, followed as they change. Panels are never more
see-through than their text allows. **Classic** is GameSnack's own, dark look
with amber. **Modern** is bolder:

- the selected game is a wide card with its large picture and logo, between
  covers which get smaller and darker away from it, and the row moves on around
  it;
- the buttons and facts on the shelf are dark glass, with a blurred piece of the
  game's picture behind them; the panels which open over the shelf let nothing
  of it through;
- the colour of buttons and glow is taken from the picture of the selected game,
  for one without a picture from the colour it is drawn in (a pale blue for a
  grey picture);
- the selected card has a soft still glow, and as another game becomes the
  selected one a light runs once round it, or the glow swells once: the
  [light](#the-light-of-modern). Only cards have one. A button or tab under the
  pointer or with the focus has a plain outline in the accent colour, a settings
  row its ring; the current category and an open `i` are tinted;
- in a window under 450 pixels high the selected card is a little smaller, for
  air around it.

Classic and Modern need none of what follows. What the DMS design reads:

| File | What |
|---|---|
| `~/.cache/DankMaterialShell/dms-colors.json` | the colours |
| `~/.local/state/DankMaterialShell/session.json` | light or dark |
| `~/.config/DankMaterialShell/settings.json` | `cornerRadius`, `fontFamily`, `fontWeight`, `fontScale`, `popupTransparency` |

(or under `$XDG_CACHE_HOME`, `$XDG_STATE_HOME` and `$XDG_CONFIG_HOME`). It only
reads them. Without DankMaterialShell the design uses dark colours of its own,
and says so in the log.

DankMaterialShell writes `dms-colors.json` with
[matugen](https://github.com/InioX/matugen), for the dynamic theme and for a
chosen one. Without matugen it does not write the file, and GameSnack uses its
own colours, or those still in the file from before. Colours in which text could
not be read are not taken either.

## Size and position of the covers

In every design, under **Display**:

- **Size of the other covers** (`cardSize`) and **Size of the selected cover**
  (`selectedSize`), each from 70% to 150%. Until you set the second it follows
  the first; `Reset` on it brings that back.
- **Outline of the selected cover** (`outline`): how thick the ring is which
  marks the selected cover while keys and pad are GameSnack's, from **None** over
  100%, as the design draws it, to 200%. With **None** there is no ring and no
  gap round the cover, only a thin faint line on its edge and its shadow or glow.
  Rings round buttons and settings stay.
- **Position of the cards** (`cardPosition`): **Bottom**, or **Top**, which puts
  the covers at the top of the screen. From the top there are then the
  categories, the line which tells where you are in the list, the covers, the
  logo and the facts, and the buttons; the large picture moves to the bottom. The
  key hints stay where they are, and keys and pad work as before.

![Modern with the cards at the top: categories and line, the cards, then the facts and the buttons](images/design-modern-top.webp)

What is too large for your window is cut to what fits: covers grow only as far
as the facts keep their room, which in a low window is not at all.

## The light of Modern

What happens round the selected card, **Light** under **Display** (`light`):

| | |
|---|---|
| **Circle** (default) | a light runs once round the edge |
| **Glow** | a soft glow round the card swells once, up and down again, in 3 s |
| **Still** | only the still glow of the selected card |

It plays when another game becomes the selected one, by pointer, keys or
controller, or because a category or a search selects it, and not again while
that one stays selected. Pressing or starting a card gives a short, quick one.
With `animations` off all are as **Still**. None of them draws anything once it
has ended.

Buttons, categories, tabs and settings rows have no light. Under the pointer or
with the focus a button, category or tab has a plain still outline in the accent
colour, which stands a little off one filled with it; a settings row has a focus
ring of its own.

`pulse` and `breathe`, which older versions have written, are read as `glow`.

## The settings file

`~/.config/gamesnack/settings.json`, or under `$XDG_CONFIG_HOME`. The file is
optional. The settings page writes it through `backend/settings.sh`, which keeps
keys it does not know and leaves the file readable by you alone (0600).

```json
{ "output": "DP-2", "selectedSize": 1.2, "cardPosition": "top", "light": "glow", "sources": { "heroic": false } }
```

| Key | Default | Meaning |
|---|---|---|
| `output` | `"DP-2"` | the output to show on (see `niri msg outputs`, on Mango `mmsg get all-monitors`); while it is not connected, nothing is shown |
| `autoNavigation` | `true` | navigation mode turns on by itself on the empty desktop |
| `design` | `"dms"` | how it looks, see [Designs](#designs): `"dms"`, `"classic"` or `"modern"` |
| `cardSize` | `1` | size of the covers which are not selected, from `0.7` to `1.5`, see [above](#size-and-position-of-the-covers) |
| `selectedSize` | as `cardSize` | size of the selected cover, from `0.7` to `1.5` |
| `outline` | `1` | thickness of the ring round the selected cover, from `0` (none) to `2` |
| `cardPosition` | `"bottom"` | where the covers are, see [above](#size-and-position-of-the-covers): `"bottom"` or `"top"` |
| `light` | `"circle"` | in the design `modern`, what happens round the selected card: `"circle"`, `"glow"` or `"still"`, see [above](#the-light-of-modern) |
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
