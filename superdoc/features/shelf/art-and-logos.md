# Art and logos - hero picture, ground, shade and logo

Behind the controls lies the picture of the selected game, fading into the wallpaper, with a blurred "ground" and a shade for readable text. All of it is in `shell/ui/`.

## How it works

- `shell/Shelf.qml:present` sets the shown game, after `settleDelay` (120 ms) when stepping, so art is not read for every game passed.
- `shell/ui/Hero.qml:show` uses two `HeroLayer`s in turn: the back one loads, `finish` swaps when it is ready, the one out of sight holds nothing.
- `shell/ui/HeroLayer.qml` picks the hero image, else the cover blurred, else a gradient (`kind`). The fade to the wallpaper is a mask painted on a `Canvas` in `Hero` with linear ramps, smoothed by the `MultiEffect`. No fade at the screen edge. *Why:* even a short one would be a bright line on a bright wallpaper.
- `shell/ui/Ground.qml` is the same picture small (at most 240 across), blurred and darkened, under the sharp art. It exists only while `backdrop` is above 0.5 (`Hero`'s `floor` Loader).
- **Trap:** do not switch a QML layer (`layer.enabled`) off and on while it is out of sight, because it can stay empty. `HeroLayer` builds its pictures anew with each game, `Ground` keeps `layer.enabled` always true, the whole ground is a `Loader`. This was a real bug: every second picture went missing while stepping (commit `ad041ac`).
- `backdrop` splits in two: `shell/ui/Theme.qml:artCover` (art and shade, 0 to 0.5) and `shell/ui/Theme.qml:groundCover` (ground, 0.5 to 1). At 0 the art is not even read.
- `shell/ui/Shade.qml` darkens behind the text, painted small and stretched. With weaker art it still keeps a least strength behind the text, so light text stays readable over a white wallpaper.
- `shell/ui/Logo.qml:measure` looks at each logo once, on a 256 px canvas copy: crops transparent padding, and `darkParts` finds connected parts the background would swallow (near black on dark, near white on a light design) and redraws them in the text colour. *Why:* Steam's logos are made for one kind of background. Colours and outlines that hang on visible parts stay.
- Under a scaled output `getImageData` reads device pixels; the code measures the ratio. Keep that. If measuring never answers, `giveUp` shows the logo as it is after 1 s.
- A logo that is missing or broken gives way to the title (`shell/ui/InfoPanel.qml:usesLogo`). With `modern` the logo sits on the wide card (`shell/ui/WideCover.qml`), and the accent and glass come from the picture, see [modern](../designs/modern.md).
- Nothing is drawn once a crossfade is over.

Tests: `tests/ui/ground.test.sh`, `tests/ui/logo.test.sh`, `tests/ui/library.test.sh`, `tests/ui/idle.test.sh`.

## Options

| Config key | Default | Meaning |
| --- | --- | --- |
| `backdrop` | `0.5` | 0 only wallpaper, 1 only picture; the page shows the reverse |
| `animations` | `true` | `false`: no crossfade |
| `design` | `"dms"` | designs change shade, blur and wash, see [design system](../designs/design-system.md) |

## Related links

- [Layout and covers](layout-and-covers.md)
- [Modern design](../designs/modern.md)
- [Online artwork](../library/online-artwork.md), [own games](../library/own-games.md)
- [layer.md: What is on screen](../../../docs/layer.md#what-is-on-screen)
- [settings.md: The settings file](../../../docs/settings.md#the-settings-file)
