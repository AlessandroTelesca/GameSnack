# Modern design - wide card, glass, accent and light

`modern` shows the selected game as a wide card among covers which shrink away from it, with glass panels, an accent taken from the game's picture and a light on the selected card. The rationale is in [docs/layer.md](../../../docs/layer.md#designs).

## How it works

All of its numbers are in `shell/ui/ModernDesign.qml`, which switches features on by `wideCard`, `frost` and `cardLight`.

### The row

- `coverScale`, `coverStretch(0)` (the wide card, about 16:9), `coverShade`, `coverLead: 1` (one card stays before the selected one). Below a window height of 450 (`lowWindow`) the selected card is smaller.
- Far cards are darkened, not faded. *Why:* a cover which the wallpaper shows through looks muddy.
- `shell/ui/WideCover.qml` draws the wide card: hero art and logo, else the cover over a blurred copy of itself, else a tinted ground with the title. It is laid out for the grown size and scaled, so nothing reflows while it grows.
- A selection by pointer moves other cards under the pointer, so it has to travel `hoverHold` (0.4 of a card) before the next one is selected.
- **Do not animate a card's own `x`, `y`, width or height**: the input mask follows them. `shell/Card.qml` puts them where they end up at once and animates the drawn face (`drawX` and so on).

### Glass

- The wallpaper is on another surface and cannot be blurred. `shell/ui/Frost.qml` draws a small blurred copy of the game's picture (`Theme.art`) under a tint. The tint alone has to keep text readable: `ModernDesign.glass` comes from `Colour.cover` against white.
- The settings page, the facts panel and the message lie over the shelf and set `solid`, so nothing shows through.

### Accent

- `shell/Shelf.qml` sets `Theme.art` (hero, else cover) and, without a picture, `Theme.artHue`, only in `modern`.
- `ModernDesign.look` runs a `ColorQuantizer` once per picture (cached in `known`); `Colour.accent` picks a colour and keeps it usable. A grey picture or no game gives `plain`. The change takes 450 ms, none with `animations` off.

### The light

This is the `light` setting, not `Design.light` (dark ink on a light ground, false here).

- `shell/ui/Light.qml`, on the selected card only (`shell/Card.qml` loads it where `cardLight`). Buttons get a still outline (`buttonRing`) instead; settings rows have only their own focus ring (`rowRingWidth`). *Why:* commit `9b53f41`: the light is for the selected card alone, once, and nothing moves at rest.
- It plays once when **another** game becomes the selected one: `shell/Shelf.qml` sets `due`, and the card's light takes it. A new panel, setting, navigation mode or showing GameSnack again must not replay it. A press or start gives a quick one (`Card.flash`).
- `circle` is one lap, drawn by `shell/ui/LightBand.qml` as gradients along eight parts of the outline (no custom shader). `glow` is rings which swell once. `still`, or `animations` off, is nothing.
- **Do not add anything that keeps running**: the effect exists only while its animation runs (`Loader` `active: run.running`).
- Tests read `lightsRunning`, `lightsStarted` and `lit` of `Design`; `GAMESNACK_LIGHT_SLOW` slows the light down.

## Using it

Choose **Modern** under Display, Design; **Light** on the same page works only in this design. See [docs/settings.md](../../../docs/settings.md#the-light-of-modern). Tests: `tests/ui/modern.test.sh`, `tests/ui/light.test.sh`, `tests/ui/controls-modern.test.sh`, `tests/ui/page-modern.test.sh`, and `modern` in `sizes.test.sh` and `position.test.sh`.

## Options

| Config key | Default | Meaning |
| --- | --- | --- |
| `light` | `"circle"` | `circle`, `glow` or `still`; `pulse` and `breathe` of older versions are read as `glow` |

## Related links

- [Design system](design-system.md)
- [Layout and covers](../shelf/layout-and-covers.md)
- [Art and logos](../shelf/art-and-logos.md)
- [Desktop surface](../shelf/desktop-surface.md)
- [Settings file](../settings/settings-file.md)
