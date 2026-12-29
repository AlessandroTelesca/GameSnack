# niri adapter - event stream and focus behaviour

`shell/compositor/Niri.qml` implements the [adapter](adapter-interface.md) with `niri msg --json event-stream` and short `niri msg` calls.

## How it works

- One stream for the life of the shell, under `setpriv --pdeathsig`. It keeps only the workspace per output, the focused workspace, each window's workspace and the focused window. Unknown events are ignored; `WindowOpenedOrChanged` also arrives for every title change and then returns early.
- When the stream ends, `shell/compositor/Niri.qml:lost` empties everything, logs once and retries after 1, 2, 5 then every 30 s. An explicit `nav` still works.
- `WorkspaceActiveWindowChanged` becomes `windowActivated`. *Why:* actions such as `focus-window` make another window active and leave the keyboard on the layer surface, so a session asked for must end on it ([navigation mode](../input/navigation-mode.md)).
- Focus rules the design depends on (head of `Niri.qml`):
  - on-demand focus goes to a **newly mapped** surface, not to one that changes its interactivity, and only on the focused output;
  - exclusive focus on the bottom layer is honoured only while no window has the focus, other surfaces that want the keys come first, and they come back afterwards; hence `autoFocus: Exclusive`;
  - a layer surface with the keys leaves no window focused, so `keysHeld` is not needed and `keysComeBack` stays true.
- The bottom layer is under windows, yet niri prefers an on-demand bottom surface for the keyboard: with a maximised window over the cards, `nav` still takes the keys. With `focus-follows-mouse`, moving onto a card or window ends a session asked for.
- niri is detected by its socket too, so a nested niri counts ([choice](adapter-interface.md)). `GAMESNACK_COMPOSITOR` overrides.

Tests: the nested niri suite, above all `tests/shell/focus.test.sh`, `tests/shell/auto.test.sh`, `tests/shell/output.test.sh` (the last two use a fake `niri` for a second output). Nested tests run with `vblank_mode=0`, see [Behaviour to know about](../../../docs/layer.md#behaviour-to-know-about).

## Related links

- [Adapter interface](adapter-interface.md)
- [Navigation mode](../input/navigation-mode.md), [Automatic mode](../input/automatic-mode.md)
- [niri's event stream](../../../docs/layer.md#niris-event-stream), [What was tried](../../../docs/layer.md#what-was-tried)
