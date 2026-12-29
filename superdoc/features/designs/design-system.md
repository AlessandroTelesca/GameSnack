# Design system - one interface, three looks

The `design` setting (`dms`, `classic`, `modern`) picks colours, type, shapes and cover geometry. Keys, pointer, pad, input mask and focus are the same in all of them.

## How it works

- `shell/ui/Design.qml` is both the base type and the `classic` design: a `QtObject` of properties and functions. `shell/ui/DmsDesign.qml` and `shell/ui/ModernDesign.qml` are `Design`s which set or redeclare what differs.
- `shell/ui/Theme.qml` (singleton) holds one instance of each (`classic`, `dms`, `modern`) and `style`, the one in effect. Anything that is not `classic` or `modern` is `dms`, also the `""` of `Settings.design` before the file is read.
- A change applies at once: what is drawn binds to `Theme`, and nothing is loaded anew.
- `Theme` repeats only the common colours and weights (`accent`, `accentBright`, `accentText`, `text`, `textDim`, `chip`, `chipHover`, `panel`, `edge`, `ground`, `font`, `regular`, `medium`, `strong`, `bold`). Everything else is read as `Theme.style.<name>`.
- What a design needs from outside is a property of `Theme`, bound elsewhere and passed to the instance: `dmsFiles` (`shell/shell.qml`), `art` and `artHue` (`shell/Shelf.qml`).
- **Do not use `Theme` in `Design.qml` or a design file**, because `Theme` holds the designs.
- `Design.light` means **dark ink on a light ground** (`shell/ui/Logo.qml` and `DmsDesign.tone` follow it). It is not the card light of `modern`, which is `Design.cardLight` plus the `light` setting (`Theme.lightStyle`).

## What a design may override

The properties of `Design.qml` are the list; its comments say what each does. The table in [docs/layer.md](../../../docs/layer.md#designs) groups them.

| Group | Examples |
| --- | --- |
| Colours, type | `accent`, `text`, `panel`, `paper`, `shade`, `halo`, `dimming`, `font`, `type()`, `tone()` |
| Shapes | `radius(role, height, textSize)`, `coverRadius()` |
| Covers and row | `coverScale()`, `coverStretch()`, `coverPlaces`, `coverGap`, `coverLift`, `coverLead`, `peek*`, `moveTime` |
| Switches for features | `wideCard`, `cardLight`, `frost`, `artBlur`, `artBleeds`, `wideTrack`, `factStar`, `arrowIcons`, `awayIcon`, `tabLine` |
| Controls | `chipFill()`, `chipInk()`, `chipEdge()`, sizes of switch, slider and field, `hoverLayer`, `buttonRing` |

- For covers, offset 0 (selected) must be the largest, and 1 the largest of the others: the ring, the row height and the room above follow from them ([layer.md](../../../docs/layer.md#designs)).
- `shell/ui/Decor.qml` draws the hover, press and focus layers and the button outline, from `hoverLayer`, `pressLayer`, `focusLayer` and `buttonRing`. `classic` has none.
- `shell/ui/Colour.js` has the contrast sums (`contrast`, `cover`) and the accent pick (`accent`).

## Add a design

1. `shell/ui/<Name>Design.qml`, with a `Design` at its root.
2. `shell/ui/Theme.qml`: an instance, and a case in `style`.
3. `shell/Settings.qml`: the name in `designs`.
4. `backend/settings.sh`: the name in `def designs` (inside `schema`) and in the header comment. The error message is built from the list.
5. `shell/ui/PaneDisplay.qml`: an option in the `design` row and its `detail` text.
6. Check `shell/ui/SettingsPage.qml:tabsNeed`: only `classic` wraps the section tabs; a new design gets one line of tabs and a page as wide as that.
7. Extend what is tied to a design's name, as far as the new one needs it:
   - `shell/Shelf.qml` binds `Theme.art`/`Theme.artHue` only for `modern` (needed for `frost` and an accent from the picture), and `shell/ui/Theme.qml` passes `art`, `hue` and `animations` to the `modern` instance alone.
   - The `light` row of `shell/ui/PaneDisplay.qml` works only for `modern` (needed for `cardLight`).
   - Only `dms` loads and waits for the DankMaterialShell files (`shell/shell.qml:lookKnown`). Other outside data needs its own `Theme` property and binding, and a place in `lookKnown` if the first frame depends on it.
8. Tests:
   - `tests/backend/settings.test.sh`: the loop over design names, the expected `designs` list and the error message.
   - `tests/shell/page.test.sh`: the design choices (labels, marks, key stepping).
   - `tests/ui/sizes.test.sh` (with its table of expected places) and `tests/ui/position.test.sh`: the `for design in ...` loops.
   - New wrappers: `controls-<name>.test.sh` and `page-<name>.test.sh` in `tests/ui/`, `alone-<name>.test.sh` (and `pointer-<name>.test.sh` if cards differ in shape) in `tests/shell/`.
9. User docs: `docs/settings.md`, `docs/layer.md`, `README.md`.

`tests/shell/settings.test.sh` fails if the lists of steps 3 and 4 differ.

## Using it

Settings page, **Display**, **Design**. See [docs/settings.md](../../../docs/settings.md#designs). Tests: `tests/ui/design.test.sh`, and `controls.test.sh` and `page.test.sh` with their `-classic` and `-modern` wrappers.

## Options

| Config key | Default | Meaning |
| --- | --- | --- |
| `design` | `"dms"` | `dms`, `classic` or `modern` (why `dms` is the default: reason not recorded) |

## Related links

- [DMS design](dms.md)
- [Modern design](modern.md)
- [Styling guide](../../ui/STYLING-GUIDE.md)
- [Layout and covers](../shelf/layout-and-covers.md)
- [Art and logos](../shelf/art-and-logos.md)
- [Settings file](../settings/settings-file.md)
- [Settings page](../settings/settings-page.md)
