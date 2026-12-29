<div align="center">

# GameSnack

A console-style game library on your desktop, behind all windows.

![niri 26.04](https://img.shields.io/badge/niri-26.04-f2b25c?style=flat-square&labelColor=22222a)
![Quickshell 0.2.1](https://img.shields.io/badge/Quickshell-0.2.1-f2b25c?style=flat-square&labelColor=22222a)
![Wayland layer shell](https://img.shields.io/badge/Wayland-layer%20shell-f2b25c?style=flat-square&labelColor=22222a)
![Status: early development](https://img.shields.io/badge/status-early%20development-8a8a96?style=flat-square&labelColor=22222a)

<a href="docs/images/shelf.webp"><img src="docs/images/shelf.webp" width="100%" alt="GameSnack on a desktop: the picture of the selected game fades into the wallpaper, with its logo, a play button, the categories and a row of covers"></a>

</div>

GameSnack shows your games on the desktop itself, on the Wayland bottom layer.
It is not a window, so it appears in no taskbar and no window list, and your
wallpaper shows through. It runs as its own Quickshell process on
[niri](https://github.com/YaLTeR/niri) and on
[Mango](https://github.com/mangowm/mango) (tested without a screen only so far);
on other wlroots compositors only the [basics](docs/install.md#compositors) work.

## What you get

- **One library:** installed games from Steam, Lutris and Heroic, non-Steam
  games, and any program you add yourself.
- **Categories, favorites and search,** with playtime and when you last played.
- **Mouse, keyboard or gamepad.** Clicks beside the covers and controls go
  through to the desktop.
- **As much wallpaper as you like:** from only the wallpaper to only the game's
  picture.
- **Out of the way when you want:** one click slides it off the screen and
  leaves a thin bar to bring it back.
- **Pictures for games that lack them,** from SteamGridDB, if you add an API key.
  Without a key nothing is sent.
- **Three [designs](#designs),** switched at any time.
- **A settings page** on the desktop, so there is no file you have to edit once
  it is on the right monitor.

## Designs

<table>
  <tr>
    <td width="50%"><a href="docs/images/design-dms.webp"><img src="docs/images/design-dms.webp" alt="The DMS design: flat buttons in the lavender of the desktop's colours, and a row of covers of which the selected one is larger"></a></td>
    <td width="50%"><a href="docs/images/design-classic.webp"><img src="docs/images/design-classic.webp" alt="The Classic design with the same game: dark buttons, with amber for the play button and the frame of the selected cover"></a></td>
  </tr>
  <tr>
    <td valign="top"><b>DMS</b>, the default, follows the colours, light or dark, and the font of <a href="https://github.com/AvengeMedia/DankMaterialShell">DankMaterialShell</a> as they change.</td>
    <td valign="top"><b>Classic</b> is dark with amber, whatever your desktop looks like.</td>
  </tr>
  <tr>
    <td width="50%"><a href="docs/images/design-modern.webp"><img src="docs/images/design-modern.webp" alt="The Modern design with the same game: the selected game is a wide card, the covers after it get smaller, and buttons and frame have the teal of its picture"></a></td>
    <td width="50%"><a href="docs/images/design-modern-light.webp"><img src="docs/images/design-modern-light.webp" alt="The cards of Modern in motion, close up: a light runs once round each of three selected cards, then a soft glow swells once round each of three more"></a></td>
  </tr>
  <tr>
    <td valign="top"><b>Modern</b> has a wide card for the selected game, dark glass, and colours taken from the game's picture.</td>
    <td valign="top">In Modern, a light runs once round the card you select (Circle), or a glow round it swells once (Glow). Still has neither.</td>
  </tr>
</table>

To switch, open the settings with the gear or `S` and choose under Display,
Design; it changes at once. DMS takes its colours from the file that
[matugen](https://github.com/InioX/matugen) writes for DankMaterialShell, and has
its own without one.
[More about the designs](docs/settings.md#designs)

## Make it yours

<table>
  <tr>
    <td width="50%"><a href="docs/images/design-modern-top.webp"><img src="docs/images/design-modern-top.webp" alt="Modern with the cards at the top: the categories and the progress line first, the row of cards under them, then the facts and the play button"></a></td>
    <td valign="top">On the settings page, in every design:<br><br>
    <b>Position</b> of the cards: bottom, or top as here<br>
    <b>Size</b> of the selected cover, and of the others<br>
    <b>Outline</b> of the selected cover, from thick to none<br>
    <b>Wallpaper:</b> how much of it shows<br>
    <b>Hotkeys</b> to show or hide GameSnack and more<br><br>
    In Modern also the <b>light</b>: Circle, Glow or Still.</td>
  </tr>
</table>

[All settings](docs/settings.md)

## In pictures

These show the DMS design.

<div align="center">
<img src="docs/images/browsing.webp" width="100%" alt="Browsing through the games: the covers move and the large picture fades from one game to the next">
</div>

<table>
  <tr>
    <td width="50%"><a href="docs/images/picture-only.webp"><img src="docs/images/picture-only.webp" alt="The picture of the selected game over the whole screen"></a></td>
    <td width="50%"><a href="docs/images/search.webp"><img src="docs/images/search.webp" alt="The search field with three matching games"></a></td>
  </tr>
  <tr>
    <td align="center">Only the game's picture, no wallpaper</td>
    <td align="center">Search in all categories</td>
  </tr>
  <tr>
    <td width="50%"><a href="docs/images/details.webp"><img src="docs/images/details.webp" alt="A panel with the source, the last time played and the playtime of a game"></a></td>
    <td width="50%"><a href="docs/images/settings.webp"><img src="docs/images/settings.webp" alt="The settings page, open at Display: design, light, the sizes of the covers, outline and position of the cards"></a></td>
  </tr>
  <tr>
    <td align="center">Details of a game</td>
    <td align="center">Settings</td>
  </tr>
</table>

<sub>The games in these pictures are made up, and so is their art.</sub>

## Quick start

You need niri (tested with 26.04) or Mango, Quickshell 0.2.1, systemd, bash and jq; see
[what works elsewhere](docs/install.md#compositors).
Lutris games, non-Steam games, gamepads and online pictures need a little more:
see [all requirements](docs/install.md#requirements).

```sh
git clone https://github.com/AlessandroTelesca/GameSnack.git
cd GameSnack
```

**1. Say which monitor to use.** GameSnack is shown on one monitor, `DP-2` unless
you say otherwise. With the wrong name you see nothing at all. This lists your
monitors; the name is the part in parentheses, such as `HDMI-A-1`:

```sh
niri msg outputs
```

Put yours in place of `HDMI-A-1`:

```sh
echo '{"output": "HDMI-A-1"}' | backend/settings.sh set
```

**2. Install and start it,** as your own user, not as root:

```sh
./install.sh --now
```

From then on it starts with niri. The program stays in this folder, so keep it.

- **Update:** `git pull`, then `./install.sh --now`.
- **Uninstall:** `./install.sh --uninstall`; your settings and data are kept.

## Controls

With the mouse, hover or turn the wheel to browse and click to play. The keys and
the gamepad work while GameSnack's monitor is focused and shows no window, or
after `gamesnack nav`.

| | Keyboard | Gamepad |
|---|---|---|
| Choose a game | Left, Right | D-pad or left stick |
| Change the category | Up, Down | Up, Down or LB, RB |
| Play | Enter | A |
| Favorite | `F` | Y |
| Details | `I` | X |
| Search | Ctrl+F, `/` | |
| Settings | `S` | Start |
| Back | Escape | B |

[All keys, buttons and commands](docs/usage.md). [Hotkeys](docs/usage.md#hotkeys)
which work everywhere, to put GameSnack away for one, are set on its settings
page.

## Status

Early development.

- Works: Steam, Lutris, Heroic and non-Steam games, games and pictures you add
  yourself, launching, keyboard navigation, starting at login, categories,
  search, favorites, game details and hiding games, automatic artwork, the
  settings page, putting GameSnack away.
- Works, but tested with simulated input only: gamepads.

## Documentation

| Page | What is in it |
|---|---|
| [Installing](docs/install.md) | requirements, updating, uninstalling, a key for niri, logs and troubleshooting |
| [Using GameSnack](docs/usage.md) | mouse, putting it away, navigation mode, all keys, commands, controller |
| [Settings](docs/settings.md) | the settings page and every key of the settings file |
| [Library](docs/library.md) | launchers, your own games, online artwork, privacy, where files are kept |
| [Development](docs/development.md) | tests and the nested test session |
| [The desktop layer](docs/layer.md) | technical details: surfaces, focus, scanning, launching, state |
