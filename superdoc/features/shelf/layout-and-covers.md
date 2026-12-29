# Layout and covers - the geometry of the shelf and the carousel

Everything on the shelf is sized from the window in `shell/Shelf.qml`: the row of covers, the categories, the facts and the buttons. Covers come from `shell/Card.qml`.

## How it works

- `shell/Shelf.qml:unit` (shorter side) and the window size drive all measures. Designs change shapes and factors, not the code path: `coverScale`, `coverPlaces`, `wideCard` and the like, see [design system](../designs/design-system.md) and [modern](../designs/modern.md).
- Widths: `shell/Shelf.qml:plainCardWidth`, then `shell/Shelf.qml:sizedWidth` for `cardSize`/`selectedSize`. Above 1 a cover grows only to `largestCardWidth`. *Why:* the facts keep their room above the row, which in a low window is little.
- `shell/Shelf.qml:places` is how many covers fit; `session.pageSize` is bound to it.
- `shell/Shelf.qml:sync` scrolls the row only as far as the selection needs (`first`), keeping one cover ahead for keys and wheel, and reuses a `Card` for as long as its game stays in the slots. A design with `coverLead >= 0` instead keeps the selection in place and moves the row.
- A pointer selection leaves the row where it is (`shell/Shelf.qml:pointing`).
- Hover: `shell/Shelf.qml:pointAt` selects only after the pointer has *moved* on a card, 120 ms (`hoverDelay`) later. In `modern` it also ignores moves shorter than `hoverHold` card widths after a selection (`heldAt`); `hoverHold` is 0 in `dms` and `classic`. *Why:* cards that appear or move under a resting pointer must not take the selection.
- `shell/Card.qml:card` is its own hit item: `x`/`y`/`width`/`height` jump to the target, `face` follows through `drawX`, `drawY`, `drawWidth`, `drawHeight`. Do not animate or transform the card itself, see [desktop surface](desktop-surface.md).
- `cardPosition: top` is `shell/Shelf.qml:turned`: categories, scroll line, covers, then text and buttons; hints stay at the bottom. Do not make `topBar`, `topTrack` or `topRow` depend on `turned`, because switching would loop.
- The ring's thickness is `shell/ui/Theme.qml:ringWidth`, which includes the factor `outline`; `0` draws no ring, only a hairline. It is drawn only in navigation mode; at rest the selection is size and hairline.
- Missing or broken cover: a gradient in a hue from the id, with the title (`shell/ui/Format.js:hue`).
- Nothing on the shelf moves at rest: the `Starting…` sign stands still. Keep it so.

Tests: `tests/ui/sizes.test.sh`, `tests/ui/position.test.sh`, `tests/ui/settings.test.sh`, `tests/ui/library.test.sh`, `tests/ui/cards-small.test.sh`, `tests/ui/cards-large.test.sh`, `tests/ui/idle.test.sh`.

## Using it

Hover, click or use keys and pad to select; the wheel steps. Sizes and position are on the settings page under Display, see [settings.md](../../../docs/settings.md#size-and-position-of-the-covers).

## Options

| Config key | Default | Meaning |
| --- | --- | --- |
| `cardSize` | `1` | unselected covers, 0.7 to 1.5 |
| `selectedSize` | follows `cardSize` | selected cover, 0.7 to 1.5 |
| `outline` | `1` | ring thickness, 0 (none) to 2 |
| `cardPosition` | `"bottom"` | `"bottom"` or `"top"` |

## Related links

- [Art and logos](art-and-logos.md)
- [Controls](controls.md)
- [Settings file](../settings/settings-file.md)
- [layer.md: What is on screen](../../../docs/layer.md#what-is-on-screen)
