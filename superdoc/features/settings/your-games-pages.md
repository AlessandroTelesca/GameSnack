# Your games pages - forms for own games and hand-set pictures

The settings section where the user adds, edits and removes own games, and sets pictures for games of a launcher. The store behind it is in [Own games](../library/own-games.md).

## How it works

- `shell/ui/PaneGames.qml` is the list. Its sub-pages: `PaneGame.qml` (the form), `PaneApps.qml` (installed apps), `PanePictures.qml` (pictures of a launcher's game), `PaneRemove.qml`. All are in `shell/ui/`.
- `shell/OwnGames.qml` runs `backend/manual.sh`, the only writer of `games.json`: arguments as they are, no shell, one job at a time, killed after 30 s. Its `changed` signal starts a library scan (`shell/shell.qml`). It lives outside the page, so a change started there ends.
- **One job pattern:** a pane calls `page.expect(own.run(steps, draftKey), pane, word)` and then gets `done(reply)` or `broke(message)`. `run` returns 0 while another change is under way, so check `own.busy` first.
- **Drafts** (`OwnGames.keep`, `draft`, `discard`) hold typed, unsaved fields by form (`new`, a game id, `art:<id>`). They survive every way of leaving the page, until Save, Cancel / Discard changes, or the end of GameSnack.
- **Save sends only what changed**, so an untouched command stays exactly as it is; with nothing changed, nothing runs (`PaneGame.save`).
- Picture fields start empty, even when a picture is set, and an empty field is not sent. *Why:* the kept copy has a name which says nothing. Removing is its own row (`clear:<kind>`), which acts at once.
- The command line is split by `shell/ui/Typed.js:split` into arguments; there are no variables, patterns or pipes. `quote` shows a saved command so that it splits back the same.
- Choosing an installed app adds it at once, with `add --desktop <id>.desktop`. Keep the `.desktop` suffix, because an id that ends in it could find another entry.
- A `manual.sh` error that names a typed picture path is shown at that field (`broke`).
- `Pictures for <title>` is offered only for the game selected on the shelf when the page was opened (`SettingsPage.shelfGame`) and only if it is not an own game.
- No message of `manual.sh` is logged, because it may hold what was typed.
- The new-game form's texts are short so that Save is in sight without scrolling; `tests/ui/page.test.sh` checks it.

## Using it

Your games lists `Add a game`, then the games; `Edit` opens the form (Name, Command, Cover, Large picture, Logo; name and command are required). Remove asks once, with `Keep it` in focus, and removes only GameSnack's entry. A gamepad cannot type: it can add installed apps and remove.

Field formats: [docs/layer.md](../../../docs/layer.md#your-games). Tests: `tests/shell/games.test.sh`.

## Related links

- [Own games](../library/own-games.md)
- [Settings page](settings-page.md)
