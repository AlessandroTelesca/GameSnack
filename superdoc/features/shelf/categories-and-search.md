# Categories and search - which games are on offer, and in which order

`shell/Session.qml` turns the library and the [user state](user-state.md) into the list the shelf shows: categories, search, favorites, hidden games and the selection.

## How it works

- `shell/Session.qml:prepare` derives entries from the library plus `favorite`, `hidden`, `launches`, and `lastPlayed` (the later of the launcher's and ours). `shell/Session.qml:currentList` picks the list, `shell/Session.qml:show` publishes it. `entries` is replaced, never changed in place.
- Categories: `all`, `favorites`, `recent` (20 latest), `source:<name>`, `hidden`. `all` is always listed, the others only when not empty; `hidden` is never in the bar. A vanished category falls back to `all`; the category is not saved.
- Default order: latest played, then title. A new source name goes into `shell/Session.qml:sourceNames`, or it sorts after the known ones.
- **Search:** every typed word must be in the title, over all non-hidden games, whatever the category. `shell/Session.qml:fold` drops case, accents and apostrophes. Choosing a category ends the search.
- Leaving navigation mode clears the search (`shell/Session.qml:endNav`). *Why:* nothing can edit it without the keyboard, and a shelf of results looks as if games were gone. After a launch it waits until the launch is over (`searchEnds`).
- **Selection keeping:** `selectedId` stays. If it is not in the new list, `show` takes the nearest neighbour in the old order (same list changed) or the first game (another category or search).
- **Favorites order:** `shell/Session.qml:move` (Shift+Left/Right in Favorites) writes the full sequence; hidden and missing favorites keep their places.
- **`Session.held`** is not a button or a mode: it is the games just launched that keep their old sort time, so nothing jumps during the launch or under the pointer. `shell/Session.qml:release` lets them move once 15 s have passed and a window closes, navigation mode starts or the library changes, or at once when the user picks a category or searches. Its wait is clamped, because the clock may have been set back.
- **Hidden games** (not [put away](put-away.md)): ids in `hidden` of `state.json`. They are in no list but `hidden` and `hiddenGames`. `shell/Session.qml:hide` queues an undo for 20 s (`undoHide`, several one by one). Unhiding a game that lacks art emits `artWanted`. Hidden games are never sent to the artwork service, see [online artwork](../library/online-artwork.md).
- The keys and pad call one function each (`left`, `accept`, `back`, ...). With the settings page open they go to it (`shell/Session.qml:toPage`), so keep new ones guarded the same way.
- Debug IPC `gamesnack-debug` drives all of this for tests.

Tests: `tests/shell/filter.test.sh`, `tests/shell/launch.test.sh`.

## Using it

Category bar, search (Ctrl+F or `/`), `F` favorite, `H` hide with the details open, `U` undo. Hidden games are brought back on the [settings page](../settings/settings-page.md).

## Related links

- [Controls](controls.md)
- [User state](user-state.md)
- [Launching](../library/launching.md)
- [Scanning](../library/scanning.md)
- [layer.md: Filters](../../../docs/layer.md#filters-what-session-offers)
