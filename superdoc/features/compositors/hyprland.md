# Hyprland adapter - event socket, hyprctl and focus behaviour

`shell/compositor/Hyprland.qml` implements the [adapter](adapter-interface.md) with Hyprland's event socket and `hyprctl`; `shell/KeyReturn.qml` brings the keyboard back to [automatic mode](../input/automatic-mode.md). **Tested headless only, untested on a live system** (Hyprland 0.57.2, nested, see [build and test](../../architecture/build-and-test.md)).

**Never start Hyprland from a session except through `tests/hyprland/hyprland.sh`.** A Hyprland with a seat of its own imports variables into the user's systemd and stops `graphical-session.target` when it ends (head of that script).

## How it works

- A `Quickshell.Io` `Socket` on `$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket2.sock` says that something changed; one short `sh -c` of three `hyprctl -j` calls (monitors, clients, activewindow) then says what is. Signals come from the difference of two answers. *Why not the events alone:* they do not say which workspace is empty. *Why a socket of the shell's own:* it is no child process, so nothing to tie to the shell's life, and a stub can stand in for it. `Quickshell.Hyprland` was not used: its models could not be tested without a Hyprland.
- Do not set the socket's `connected` to false from its own handlers, because Quickshell 0.3.2 crashed on it in the test. A lost socket or a failed answer is retried after 1, 2, 5, then 30 s.
- Workspaces are named by `address` (0.57) or `id` (older). An output is empty if no mapped, not hidden window is on its workspace nor on the special workspace shown over it. A pinned window needs no case of its own: Hyprland moves it to the workspace shown.
- `focusOutputCommand` tries the Lua dispatch (`hl.dsp.focus({ monitor = "..." })`), then the older `focusmonitor NAME`, and takes only the reply `ok` for success. *Why:* a Lua config refuses the words, and a monitor not found exits 0. The name is escaped for the Lua string and passed to the shell as its own argument. Do not build it into the script text.
- A window which opens on a visible workspace is reported as `windowActivated` too, so that a session asked for ends. *Why:* Hyprland gives it no keys while a layer surface has them.
- `focusedWindowId` is null while `keysHeld`, one event loop later, as on [Mango](mango.md).

## Focus behaviour measured

With layer surfaces on the bottom layer, keys sent by `wtype`:

| What happens | Keyboard |
| --- | --- |
| an on-demand or exclusive surface is mapped | it gets the keys, also over a window, a fullscreen one or the special workspace |
| an existing surface changes its interactivity | on-demand gets nothing, exclusive does |
| a window opens while the surface has the keys | the surface keeps them; the window gets them when the surface is unmapped |
| another surface above, on-demand or exclusive | it takes them; they **do not come back** when it goes, not for an exclusive bottom surface either |
| switch to an empty workspace or monitor | the surface keeps them |
| switch to a workspace or monitor with a window | the window gets them |
| pointer moves onto a window (`follow_mouse`) | the window gets them |
| click on a bottom surface which wants no keys, with a window there | the keys go from the key surface; on an empty workspace they stay |
| a lock screen, a reload of the config | covered by `tests/hyprland/auto.test.sh` |

So `autoFocus` is on-demand (exclusive gains nothing) and `keysComeBack` false: `KeyReturn.qml` maps the key surface anew once `hyprctl -j layers` shows nothing new on the top and overlay levels, and `KeyGrabber.qml:reclaim` does it after a click.

## Using it

`hyprctl` and `sh` must be on `PATH`. Nothing to set. Hotkeys are not written for Hyprland: bind `gamesnack nav` yourself (see [hotkeys](../settings/hotkeys.md)).

Tests: `tests/compositor/hyprland.test.sh` (stub `hyprctl` and event socket, no Hyprland needed), `tests/hyprland/{auto,manual,monitor}.test.sh` (real Hyprland, nested).

Not tried: a real screen, mouse or keyboard, a Hyprland older than 0.57 (the older answers and dispatch words are stubbed only), XWayland windows, grouped windows.

## Related links

- [Adapter interface](adapter-interface.md)
- [Mango](mango.md), which shares the way the keys are fetched back
- [Automatic mode](../input/automatic-mode.md), [Navigation mode](../input/navigation-mode.md)
