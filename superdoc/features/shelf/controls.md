# Controls - categories, search field, facts, buttons, message and hints

The pointer controls of the shelf. They work at rest and in navigation mode, and the press behaviour differs between the two.

## How it works

- **Act on press in navigation mode.** A click on the visible surface makes niri take the keyboard from the key surface, and Qt cancels the click. So every control uses `shell/ui/Press.qml:activateOnPress`, bound to `session.navActive`, and acts on release at rest. `shell/Card.qml` has its own `MouseArea` doing the same (`spent`).
- **Then fetch the keys back:** a control that does not end the mode emits `shell/Session.qml:keysTaken` (mostly on `touched`), and `shell/KeyGrabber.qml:reclaim` remaps the key surface. `shell/Shelf.qml:activate` emits it only if nothing was started. A control without both ends navigation mode with one click. See [layer.md: A click on a control](../../../docs/layer.md#a-click-on-a-control-during-navigation-mode).
- The put-away arrow emits no `keysTaken`: GameSnack is leaving.
- `shell/ui/Chip.qml` and `shell/ui/CloseButton.qml` wrap `Press`. Panels (`Details`, `Toast`) have a background `Press` so a miss does not click through.
- Hit items must be listed in `shell/Shelf.qml:collectHitItems` and follow the [mask rule](desktop-surface.md).
- `shell/ui/CategoryBar.qml:arrange` lays out chips; if they do not all fit it scrolls to the current one between two arrows. `choices` is false for `All` alone, or `All` plus one source with the same games: then only the search button shows. It reports its own hit items (`collect`).
- The search field only *shows* text; the key surface takes the input. The caret does not blink, because that would draw frames for as long as it is there.
- **Two "facts" things:** `shell/ui/InfoPanel.qml` is the logo or title with one line of facts; `shell/ui/Details.qml` is the panel opened by `i` with Favorite and Hide. Details follows the selection at once, InfoPanel follows `shown`.
- `shell/ui/PlayButton.qml` keeps its size while `busy`, so nothing beside it moves.
- `shell/ui/Toast.qml` is the hidden-game message (Undo, All hidden) or `Could not start <title>`; a failed start goes first. It sits in the category row if there is room, else at the top, or at the bottom above the hints with `cardPosition: top`.
- `shell/ui/Hints.qml` shows only in navigation mode and takes no pointer; low-`rank` hints are dropped first. The list is `shell/Shelf.qml:keyHints`, pad names come from `shell/ui/Pads.js`. Change it with the key map.
- Dates and playtimes are formatted by `shell/ui/Format.js:facts`.

Tests: `tests/ui/controls.test.sh`, `tests/ui/controls-classic.test.sh`, `tests/ui/controls-modern.test.sh`, `tests/shell/pointer.test.sh`.

## Using it

The row by the covers: search, categories, gear, put-away arrow. Play and `i` are above that row, or with `cardPosition: top` below the covers. The keys are in [navigation mode](../input/navigation-mode.md).

## Related links

- [Categories and search](categories-and-search.md)
- [Settings page](../settings/settings-page.md)
- [Gamepad](../input/gamepad.md)
- [layer.md: What is on screen](../../../docs/layer.md#what-is-on-screen)
