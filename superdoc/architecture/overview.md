# Architecture Overview

Read this first. It says where things are and links to the page on each capability instead of repeating it. All pages are listed in the [contents](../README.md).

## Big picture

GameSnack is a console-style game library on the Wayland bottom layer, for niri and Mango: one Quickshell (QML) process of its own, a bash and `jq` backend and two small C helpers. `shell/shell.qml` wires it together. Everything about what the user is doing hangs off `shell/Session.qml`, which lives outside any window, so it survives the output going away. The windows only draw it.

## Process model

One shell per Wayland session; everything else is a short-lived or supervised child, and games are not children at all. See [process model](process-model.md) before starting any process from the shell.

## Data flow

Each launcher adapter prints one source's installed games; `scan.sh` merges them into `library.json`; the shell reads that file, adds what the user chose (`state.json`, `settings.json`) and draws the result. Keys, pad and pointer all end in `Session` functions, and starting a game goes from there to the launcher.

```
backend/adapters/*.sh        one per source
      │  JSON
backend/scan.sh              merge, join duplicates, hand-set art   (run by shell/Scanner.qml)
      │  writes library.json
shell/Library.qml            reload
      │
shell/Session.qml:refresh    ◄── shell/UserState.qml, shell/Settings.qml
      │  entries, selected
shell/Shelf.qml:sync         drawn in shell/DesktopLayer.qml

shell/KeyGrabber.qml (keys)   shell/Controller.qml (gamesnack-pad)   shell/Shelf.qml (pointer)
      └───────────────────────────────┬───────────────────────────────┘
                      shell/Session.qml:activate
                                      ▼
                      shell/Launcher.qml:launch      transient systemd user unit
```

*Why:* `settings.json`, `games.json` and `state.json` have one writer each (`backend/settings.sh`, `backend/manual.sh`, `shell/UserState.qml`), so two writers cannot undo each other.

Around that spine: the [compositor adapter](../features/compositors/adapter-interface.md) tells the shell about focus and windows, `shell/AutoNav.qml` turns navigation on by itself, and `bin/gamesnack` drives the running shell over Quickshell IPC (`IpcHandler` in `shell/shell.qml`).

## Module map

### shell/

| Path | Role |
| --- | --- |
| `shell/shell.qml` | wiring, the slide in and out, the `gamesnack` IPC target |
| `shell/Session.qml` | list, categories, search, selection, navigation, the settings page's being open |
| `shell/{Library,UserState,Launcher}.qml` | read `library.json`; only writer of `state.json`; start games |
| `shell/{Scanner,ArtFetch}.qml` | when to scan; when to fetch online pictures |
| `shell/{Settings,OwnGames,Hotkeys,MonitorTrial}.qml` | run `settings.sh`, `manual.sh`, `hotkeys.sh`; the output trial |
| `shell/DesktopLayer.qml`, `shell/Handle.qml` | the visible surface and its input mask; the bar while put away |
| `shell/{Shelf,Card}.qml` | layout of everything drawn and its hit items; one cover |
| `shell/{KeyGrabber,OutputFocus}.qml` | key surface and key map; focus to the output and back |
| `shell/{AutoNav,KeyReturn}.qml` | automatic mode; fetch the keys back on Mango |
| `shell/Controller.qml` | runs the pad helper and guards it |
| `shell/Dms.qml` | reads and watches DankMaterialShell's files |

### shell/compositor/

`Compositor.qml` and `Choice.js` pick the adapter; `Adapter.qml` is the interface; `Niri.qml`, `Mango.qml`, `Generic.qml` implement it.

### shell/ui/

| Path | Role |
| --- | --- |
| `{CategoryBar,InfoPanel,Details,PlayButton,Toast,Hints}.qml` | the controls of the shelf |
| `{Hero,HeroLayer,Ground,Shade,Logo}.qml` | art behind the controls, and the title image |
| `{Theme,Design,DmsDesign,ModernDesign}.qml`, `{Colour,Dms}.js` | tokens in effect and what each design changes |
| `{WideCover,Frost,Light,LightBand}.qml` | parts only `modern` uses |
| `{Press,Chip,CloseButton,Icon,Decor}.qml` | shared controls |
| `SettingsPage.qml`, `Pane*.qml`, `SettingsRow.qml` | settings page, its panes and rows |
| `{Format,Pads,Typed}.js` | facts line and file URLs; pad button labels; parsing typed commands |

### The rest

| Path | Role |
| --- | --- |
| `backend/scan.sh`, `backend/adapters/` | scan, launcher adapters, merge |
| `backend/lib/` | Steam installation, `games.json` readers, VDF parser, compositor detection |
| `backend/{settings,manual}.sh` | only writers of `settings.json` and `games.json` |
| `backend/{artwork,hotkeys}.sh` | SteamGridDB fetch and apply; binds in the compositor's config |
| `native/` | `shortcuts2json` and `gamesnack-pad` (`padlogic.{c,h}`), built with meson |
| `bin/gamesnack` | CLI: run, IPC client, own-game commands |
| `systemd/` | unit template and lock pre-check |
| `install.sh` | per-user install and uninstall |
| `tests/` | bash tests, `run.sh`, harnesses in `nested/` and `mango/`; see [build and test](build-and-test.md) |
| `docs/` | user-facing documentation, not part of this knowledge base |

## Where to look for X

- **CLI command:** `bin/gamesnack:ipc` and the handler beside `shell/shell.qml:statusJson`. See [command line](../features/operations/cli.md).
- **Install, uninstall, unit:** `install.sh:check_ownership`, `install.sh:write_unit`, `systemd/gamesnack.service.in`.
- **New child process from the shell:** copy `shell/Scanner.qml:scan` (`setpriv --pdeathsig` and a watchdog).
- **Add a launcher:** `backend/scan.sh:contract`, then `shell/Session.qml:sourceNames`. See [scanning](../features/library/scanning.md).
- **Duplicate or merged games:** `backend/scan.sh:join_entries`, `backend/adapters/shortcuts.sh:starts`.
- **A game does not start:** `shell/Launcher.qml:finished`.
- **What goes to the network:** `backend/artwork.sh:request`, paced by `shell/ArtFetch.qml:due`.
- **Which games show, in which order:** `shell/Session.qml:currentList`.
- **Persist a new user choice:** `shell/UserState.qml:change`.
- **No clicks on something drawn:** `shell/Shelf.qml:collectHitItems`, `shell/ui/Press.qml:activateOnPress`.
- **Cover size or position:** `shell/Shelf.qml:sync`, `shell/Shelf.qml:sizedWidth`.
- **What a key does:** `shell/KeyGrabber.qml:command` and the `shell/Session.qml` function it calls.
- **Pad button:** `shell/Controller.qml:actions`; the protocol is the head of `native/gamesnack-pad.c`.
- **When automatic mode turns on or stays off:** `shell/AutoNav.qml:drop`.
- **Add a compositor:** `shell/compositor/Compositor.qml:adapter`, `shell/compositor/Choice.js:compositor`, `backend/lib/compositor.sh:compositor`.
- **Add a setting:** `backend/settings.sh:schema`, `shell/Settings.qml:valid`. Recipe in [settings file](../features/settings/settings-file.md).
- **Settings row or section:** `shell/ui/SettingsPage.qml:sections`, `shell/ui/Pane.qml:row`.
- **What a hotkey writes:** `backend/hotkeys.sh:niri_apply`, `backend/hotkeys.sh:mango_apply`.
- **Monitor switching:** `shell/MonitorTrial.qml:revert`, `shell/shell.qml:followMonitor`.
- **Design:** `shell/ui/Theme.qml:style`, `shell/ui/Design.qml`; rules in the [styling guide](../ui/STYLING-GUIDE.md).
- **DankMaterialShell colours not followed:** `shell/Dms.qml:Followed`, `shell/ui/Dms.js:colours`.
- **Modern accent or light:** `shell/ui/ModernDesign.qml:look`, `shell/ui/Light.qml:play`.
- **Nested or Mango test:** `tests/shell/lib.sh:enter_nested`, `tests/mango/lib.sh:enter_mango`.
