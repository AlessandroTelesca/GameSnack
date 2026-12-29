# Terminology

Project-specific vocabulary. When the user uses a term defined here, use the same
meaning.

**If the user uses a non-standard term that is not defined here, ask what they mean by
it before acting on it.** Once its meaning is clear, add it to this file. Keep this
file up to date automatically: whenever the user introduces or clarifies a term, add or
amend the entry here.

**Keep every entry short: what the term is, and where to read more.** One or two
sentences, about 200 characters. Details, behaviour, option names, history and rationale
belong on the linked doc page. If that page doesn't exist and there is more to say, write
the page; don't grow the entry. When you amend an entry, trim it to this form instead of
appending. This file stays in context for the whole session.

## Terms

- **put away** — all of GameSnack slid off screen, leaving the **handle**. CLI `hide`, but `status.hidden` means this too. [Put away](../features/shelf/put-away.md)
- **hidden** — of a game: the user hid it (`state.json` `hidden`). Not "put away". [Categories](../features/shelf/categories-and-search.md)
- **shelf** — everything drawn for browsing (`Shelf.qml`). But IPC `hideShelf`/`showShelf`/`toggleShelf` act on all of GameSnack. [Put away](../features/shelf/put-away.md)
- **the shell** — GameSnack's Quickshell process (`shell/`); not bash, not a desktop shell. [Overview](../architecture/overview.md)
- **surface / key surface (grabber)** — a layer-shell window; the key surface is the 1x1 one that holds the keyboard. [Navigation](../features/input/navigation-mode.md)
- **hit item** — a drawn item whose rectangle is in the input mask, so it takes the pointer. [Desktop surface](../features/shelf/desktop-surface.md)
- **navigation mode (nav) / automatic mode** — GameSnack holds the keyboard; automatic: it turned that on itself on an empty desktop. [Automatic](../features/input/automatic-mode.md)
- **session** — say which: `Session.qml` (what the user is doing), a navigation session (`navRound`), or the login/Wayland session. [Processes](../architecture/process-model.md)
- **held** — `AutoNav.held`: automatic mode stays off; `Session.held`: launched games keep their place; `Controller.held`: pad buttons. [Automatic](../features/input/automatic-mode.md)
- **compositor adapter** — QML object with the niri or Mango specifics (`shell/compositor/`). [Interface](../features/compositors/adapter-interface.md)
- **launcher adapter / source** — `backend/adapters/NAME.sh` listing one source's games; the source also prefixes ids. [Scanning](../features/library/scanning.md)
- **shortcuts** — Steam's non-Steam games, never hotkeys. [Shortcuts](../features/library/non-steam-shortcuts.md)
- **own games** — games added by hand; "manual" in code, "Your games" in the UI. [Own games](../features/library/own-games.md)
- **art / pictures** — cover, hero and logo; code says art, the UI says pictures. [Own games](../features/library/own-games.md)
- **card / cover / hero / logo** — carousel item / portrait art / large background picture / title image. [Art](../features/shelf/art-and-logos.md)
- **ground / shade / backdrop** — blurred picture under the art / darkening behind text / how much pictures cover the wallpaper. [Art](../features/shelf/art-and-logos.md)
- **InfoPanel / Details** — logo or title with a line of facts / the panel opened by `i`. [Controls](../features/shelf/controls.md)
- **design** — `dms`, `classic` or `modern` (setting `design`); `Design.qml` is the base type and is `classic`. [Design system](../features/designs/design-system.md)
- **DMS** — DankMaterialShell, an external desktop shell, or the `dms` design named after it; say which. [DMS](../features/designs/dms.md)
- **light** — the `modern` card effect (setting `light`). `Design.light` is different: dark ink on a light ground. [Modern](../features/designs/modern.md)
- **pane / section / sub-page** — a pane is a settings-page panel with rows: a top tab (section) or opened from a row (sub-page). [Settings page](../features/settings/settings-page.md)
- **page / row** — settings page and settings row, but `Session.page()` pages through games and "the row" is the covers. [Settings page](../features/settings/settings-page.md)
- **monitor trial** — the time in which a new output must be confirmed, else it goes back. [Monitor](../features/settings/monitor-choice.md)
