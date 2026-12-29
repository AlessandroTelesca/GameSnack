# Settings page - sections, panes and rows

A panel drawn on the `gamesnack` surface, never a window. It is opened by the gear, `S` or Ctrl+, in navigation mode, Start on a pad, or `gamesnack settings`.

## How it works

- `shell/DesktopLayer.qml` loads `shell/ui/SettingsPage.qml` only while `Session.settingsOpen` is true. It gets keys and buttons as `Session.pageInput` and handles them in `input`.
- **Model:** `sections` lists the top `Pane`s: `display`, `behaviour`, `launchers`, `games`, `hidden`, `artwork`, `pad`. `pad` is the controller section; it is the QML id, and its pane `key` is `controller`. `open` pushes a sub-page, `close` pops it, `home` returns to the section. While a monitor is on trial `pane` is the confirm pane.
- **A pane** (`shell/ui/Pane.qml`) has `key`, `title`, `ids` (rows in order) and `row(id)`. The row kinds are listed at the top of that file. `shell/ui/SettingsRow.qml` draws them; keys, pad, pointer, scrolling and hints (`keyHints`) follow from the kind.
- Row ids must stay the same while a row lasts, because focus is held by id. Moving the focus and opening a sub-page call the pane's `cancel()`.
- **Values:** rows read `page.value(key)` and write with `put`, `restore`, `putSource` or `putButtons`, not `prefs.change` directly (the API key in `PaneKey`, which no row reads back, is the exception). *Why:* `pending` holds what is on its way, so that a second step goes on from the first.
- Escape and B close one thing at a time (`leave`): a wait, then a monitor trial, a sub-page, the page. Start, Ctrl+, and `×` close the page.
- **The page and the keyboard are apart.** `settingsOpen` does not follow `navActive`. `Session.endNav` closes the page only for `command`, `put away` and `output gone`. Without the keyboard (`keyboard`) the page shows no focus, says `Click to continue`, and `hovered` ignores the pointer. A press emits `Session.keysTaken()`, which starts navigation mode again. Every new control must do the same, see [Navigation mode](../input/navigation-mode.md).
- **Scrolling:** while more follows below, the rows give up a strip at the end of the view for the arrow (`view.strip`), above it they fade. *Why:* the arrow then lies on no row. `reveal` counts both; keep it in step when changing that layout.

### Typing fields

- The page only draws fields. The text goes into one of two hidden `TextInput`s of `shell/KeyGrabber.qml` (plain and masked), held as `Session.entry`. *Why:* clipboard, dead keys and input methods are then those of Qt.
- A `field` row with `store` is begun by `syncEntry` when it has the focus; `store(text)` gets every change and Enter calls `activate()`. A masked field is begun by its own pane (`shell/ui/PaneKey.qml`, `beginEntry(…, true)`). The stored key is never read back; the page knows only `hasArtworkKey`.
- `shell/ui/Typed.js` turns text into meaning: `split` (command line to arguments, no shell), `quote` (the reverse), `picture` (a path or `file://` address).

## Recipe: add a section or row

- **A row:** add its id to the pane's `ids` and a `case` in `row(id)` with the right `kind`. Give `reset` if it has a default, `enabled: prefs.writable` if it writes. A new setting: see [Settings file](settings-file.md).
- **A section:** write a `Pane`, instantiate it next to the others in `SettingsPage.qml` and add it to `sections`. The tab comes from `title` and `note`.
- **A sub-page:** declare the `Pane` with `page` in its parent pane and call `page.open(it)` from a button's `activate()`. `opened()` and `closed()` are called.
- **A list:** build `ids` from the data (`game:<id>`); give an empty list a `note` row.
- **A wait:** set `waiting`; `cancel()` must end it; mark the row with `lit`. For a wait for keys also set `waitsForKey` and `Session.keyWanted`, and take `Session.keyTaken`.

## Using it

Sections: Display, Behavior (automatic navigation and [hotkeys](hotkeys.md)), Launchers, [Your games](your-games-pages.md), Hidden games, Online pictures, [Controller](controller-remap.md). Key and pad table: [docs/layer.md](../../../docs/layer.md#the-settings-page).

Tests: `tests/shell/page.test.sh`, `stay.test.sh`, `typed.test.sh` (all in `tests/shell/`), and `tests/ui/page.test.sh` (layout: nothing overlaps or is cut), with `page-classic` and `page-modern` variants.

## Related links

- [docs/layer.md, Adding to the page](../../../docs/layer.md#adding-to-the-page), [Typing](../../../docs/layer.md#typing)
- [Monitor choice](monitor-choice.md)
- [Navigation mode](../input/navigation-mode.md)
