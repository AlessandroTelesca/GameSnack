# DMS design - following DankMaterialShell

Two things are called DMS: **DankMaterialShell**, an external desktop shell, and **the `dms` design**, GameSnack's default, which draws like it and follows its colours, light or dark, corners and font. This page is about the design.

## How it works

- `shell/Dms.qml` reads the files of DankMaterialShell. It only reads them, and creates no directory. `shell/shell.qml` loads it (the `LazyLoader` `dmsFiles`) only while `design` is `dms`, and binds its `values` to `Theme.dmsFiles`.
- `shell/ui/Dms.js` checks what was read (`colours`, `palette`, `options`). `shell/ui/DmsDesign.qml` turns it into a `Design`.

| File | Variable (fallback under `$HOME`) | Used |
| --- | --- | --- |
| `DankMaterialShell/dms-colors.json` | `XDG_CACHE_HOME` (`.cache`) | colours, `dark` and `light` sets |
| `DankMaterialShell/session.json` | `XDG_STATE_HOME` (`.local/state`) | `isLightMode` |
| `DankMaterialShell/settings.json` | `XDG_CONFIG_HOME` (`.config`) | `cornerRadius`, `fontFamily`, `fontWeight`, `fontScale`, `popupTransparency` |

### Live following, and when files are missing or wrong

- Each file is a `Followed` in `Dms.qml`: watched, and read again 150 ms after a change. Text which is not a JSON object is read once more before it is given up, as it may be half written.
- A file which failed to load is tried again every 3 s. *Why:* a missing file, perhaps with its directory, cannot be watched.
- One used colour missing or not `#rrggbb`, or text not readable in them, replaces the whole mode with the Material 3 baseline colours (`own` in `Dms.js`). Readable means `on_surface` and `on_surface_variant` at 4.5:1 and `on_primary` on `primary` at 3:1.
- A number out of range is cut to it, a wrong type takes the default. A `popupTransparency` over 1 is read as percent (older versions). A font which is not installed is tried without ` Variable`, then Inter and others.
- Only trouble with the colours is logged: one `gamesnack: design: ...` line (`Dms.qml:complain`), as info if the colour file is absent (no DankMaterialShell is not a fault), else as a warning.

### The first frame

- No surface is made before the files are read (`lookReady` and `lookKnown` in `shell/shell.qml`), and `Dms.qml` blocks on them in `Component.onCompleted` (`waitForJob`). *Why:* the first frame would otherwise be drawn in other colours. Do not make these loads asynchronous.
- Missing files do not hold the surfaces back: `values` is an object with `null` members. `lookReady` latches, so a later change of design is drawn as it comes.

### Readability

- The wallpaper behind may be anything, so `DmsDesign` computes how opaque panels (`solid`, `filling`) and the shade must be with `Colour.cover` against white (dark mode) or black (light mode). `popupTransparency` applies only as far as the text stays readable.
- In this design `Design.light` follows `isLightMode`; it means dark ink on a light ground.
- `dimming: 0`: text is never faded.

## Using it

Choose **DMS** under Display, Design. What is and is not taken over: [docs/layer.md](../../../docs/layer.md#designs) and [docs/settings.md](../../../docs/settings.md#designs). Tests: `tests/ui/design.test.sh` (made-up colours; changing, vanishing and broken files; contrast on screenshots).

## Related links

- [Design system](design-system.md)
- [Styling guide](../../ui/STYLING-GUIDE.md)
- [Settings file](../settings/settings-file.md)
- [Desktop surface](../shelf/desktop-surface.md)
