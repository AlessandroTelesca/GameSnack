# GameSnack - Documentation

GameSnack is a console-style game library on the Wayland bottom layer, for niri and Mango. Start at the [architecture overview](architecture/overview.md). This folder is for agents; user documentation is in `docs/`.

## architecture/ - how the code fits together

- [Overview](architecture/overview.md) - data flow, module map, where to look. **Start here.**
- [Process model](architecture/process-model.md) - one shell per login session, its helpers and locks.
- [Build and test](architecture/build-and-test.md) - build, test suites, harnesses, how not to end your session with Mango.

## features/operations/ - running and installing

- [Command line](features/operations/cli.md) - the `gamesnack` command and the IPC targets.
- [Install and service](features/operations/install-and-service.md) - `install.sh` and the systemd unit.

## features/input/ - keys and gamepad

- [Navigation mode](features/input/navigation-mode.md) - keyboard control from the bottom layer.
- [Automatic mode](features/input/automatic-mode.md) - navigation on an empty desktop.
- [Gamepad](features/input/gamepad.md) - the shell side of pad control.
- [Pad helper](features/input/pad-helper.md) - `gamesnack-pad` and its line protocol.

## features/compositors/

- [Compositor adapter interface](features/compositors/adapter-interface.md) - what GameSnack needs of a compositor.
- [niri adapter](features/compositors/niri.md) - event stream and focus.
- [Mango adapter](features/compositors/mango.md) - watch streams and fetching the keys back.

## features/library/ - which games there are

- [Scanning](features/library/scanning.md) - launcher adapters merged into `library.json`.
- [Steam](features/library/steam.md) - installed games from one Steam installation.
- [Non-Steam shortcuts](features/library/non-steam-shortcuts.md) - games the user added to Steam.
- [Lutris](features/library/lutris.md) - games from Lutris' database.
- [Heroic](features/library/heroic.md) - Epic, GOG, Amazon and sideloaded games.
- [Own games](features/library/own-games.md) - games and pictures added by hand.
- [Online artwork](features/library/online-artwork.md) - missing pictures from SteamGridDB.
- [Launching](features/library/launching.md) - every game in its own systemd user unit.

## features/shelf/ - what is on screen

- [Desktop surface](features/shelf/desktop-surface.md) - the bottom-layer window and its input mask.
- [Put away](features/shelf/put-away.md) - slide GameSnack off, keep a handle.
- [Layout and covers](features/shelf/layout-and-covers.md) - geometry and carousel.
- [Art and logos](features/shelf/art-and-logos.md) - hero picture, ground, shade, logo.
- [Controls](features/shelf/controls.md) - categories, search, facts, buttons, hints.
- [Categories and search](features/shelf/categories-and-search.md) - which games are offered, in which order.
- [User state](features/shelf/user-state.md) - `state.json`.

## features/settings/

- [Settings file](features/settings/settings-file.md) - `settings.json`, its rules and writer.
- [Settings page](features/settings/settings-page.md) - sections, panes, rows.
- [Your games pages](features/settings/your-games-pages.md) - forms for own games and pictures.
- [Controller remap](features/settings/controller-remap.md) - which pad button does what.
- [Monitor choice](features/settings/monitor-choice.md) - the output setting and its trial.
- [Hotkeys](features/settings/hotkeys.md) - global keys in the compositor's config.
- [Hotkeys on Mango](features/settings/hotkeys-mango.md) - the Mango format.

## features/designs/

- [Design system](features/designs/design-system.md) - one interface, three looks.
- [DMS design](features/designs/dms.md) - following DankMaterialShell.
- [Modern design](features/designs/modern.md) - wide card, glass, accent, light.

## ui/

- [Styling guide](ui/STYLING-GUIDE.md) - rules and snippets for UI code.

## claude-instructions/ - mandatory rules for agents

- [Working with the Docs](claude-instructions/documentation.md) - read before, update after.
- [Version policy](claude-instructions/documentation-version-policy.md) - manual: versions and dates are the human's.

## meta/

- [Terminology](meta/TERMINOLOGY.md) - project words that are easy to misread.
