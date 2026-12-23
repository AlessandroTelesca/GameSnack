# The desktop layer: surfaces, input and keyboard focus

Measured and tested with niri 26.04 and Quickshell 0.2.1.

## Surfaces

| Namespace | Exists | Size | Input | Keyboard interactivity |
|---|---|---|---|---|
| `gamesnack` | while the configured output is connected | the output, minus what bars reserve | the cards only | always `none` |
| `gamesnack-keys` | only during navigation mode | 1 x 1, top left | none | `on-demand` |

Both are layer-shell surfaces on the bottom layer with exclusive zone 0. There
is never an xdg toplevel: GameSnack must not show up as a window in bars.

**Input mask** (`DesktopLayer.qml`): one `Region` per card, everything else
clicks through. In Quickshell 0.2.1 a `Region { item }` follows only that
item's own `x`, `y`, `width` and `height`, not those of its parents, and not
`scale`. Cards are therefore direct children of an item at the window origin
and are moved and resized, never transformed.

## Keyboard focus

At rest GameSnack has no keyboard focus, and clicking a card takes none.

Navigation mode, in order:

1. `gamesnack nav` sets `navActive`.
2. `OutputFocus.qml` asks niri for the focused output. If it is not the
   configured one, it runs `niri msg action focus-monitor` first, because niri
   only gives the keyboard to surfaces on the active output. niri moves the
   mouse pointer to that output when it does. If niri cannot be asked or fails,
   one line is logged and the next step is taken anyway.
3. `gamesnack-keys` is mapped. niri gives on-demand focus to a newly mapped
   surface, so the keys arrive without a click.
4. `WindowWatch.qml` follows `niri msg event-stream` until the mode ends.

It ends on:

| Cause | How it is noticed | Previous output |
|---|---|---|
| Escape, `nav off` | key, IPC | focused again |
| no focus within 1 s (fullscreen window, overview) | timer, one log line | focused again |
| Enter, pressing a card | key, pointer | stay |
| click elsewhere, new window, most focus key bindings, output or workspace change | the key surface loses the keyboard | stay |
| window focused by an action that leaves the keyboard where it is | event stream | stay |
| configured output gone or changed in the settings | settings, screens | stay |

## What was tried

| Way | Result |
|---|---|
| visible surface, `none` changed to `on-demand` | keys never arrive: niri grants on-demand focus on mapping or a click, not on a change |
| visible surface, `exclusive` | works on an empty workspace only: on the bottom layer niri honours it only without windows |
| visible surface `on-demand`, unmapped and mapped again | keys arrive, but **all cards blink**: the surface is destroyed and recreated, about 14 ms without a buffer at 60 Hz, blank in 53 of 651 screen captures over 30 switches |
| separate tiny surface, mapped for the mode (**chosen**) | keys arrive, visible surface untouched: 0 of 651 and 0 of 652 captures differ over 30 switches |

## Do not change carelessly

- The visible surface stays at `none`. Giving it any other value lets a click
  on a card take the keyboard from the window the user is typing in.
- **Pressing** a card activates it during navigation mode, releasing it at
  rest. The press makes niri take the keyboard away, on which Qt cancels the
  click: one held for more than an instant never completes.
- The window watch is needed. Some niri actions, from a key binding or its IPC
  (`focus-window`, `focus-window-previous`, switching between floating and
  tiling), make another window active and leave the keyboard on the layer
  surface. Without the watch navigation mode would survive them. (Focusing
  the window that is already active changes nothing and is not noticed.)
- `gamesnack run` holds a lock on a file descriptor that children inherit. A
  `niri msg` call must be short-lived (there is a 1 s watchdog), and the event
  stream runs under `setpriv --pdeathsig` so that it cannot outlive a crash.
- The focus-lost check only counts after the keyboard has arrived once, and a
  key surface on its way out must not end the next navigation session
  (`navRound`).

## Behaviour to know about

- The bottom layer is under windows, but niri prefers an on-demand bottom
  surface to them for the keyboard. With a maximized window over the cards,
  `nav` takes the keys although the indicator cannot be seen. Escape leaves.
- With niri's `focus-follows-mouse`, moving the pointer onto a card or a window
  ends navigation mode. The card is still selected, and a click activates it.
- At rest nothing is drawn: over 10 s no frames, no Wayland messages and less
  than 10 ms of CPU time. The same CPU figure with navigation mode on.
- A surface that niri is not showing gets about one frame callback a second,
  and Mesa then stalls the drawing thread while it waits. In the nested tests
  this delayed keys for long enough to fail them; they run with `vblank_mode=0`.

## Testing

`tests/run.sh` runs everything in a nested niri: `tests/shell/` has the layer,
focus, pointer and output tests. The pointer is `tests/nested/vpointer.c`
(`zwlr_virtual_pointer_v1`); `tests/shell/probe` is a window that logs what it
gets, and `tests/shell/floor` a background surface that proves click-through.
The nested niri has one output, so `output.test.sh` stands a fake `niri` in
GameSnack's `PATH`.

Only a session with two monitors can confirm:

- `nav` from the other monitor really moves niri's focus, takes the keys, and
  Escape brings focus and pointer back;
- the behaviour next to the real DMS bar, its popups and notifications;
- that no blink is visible at the monitor's real refresh rate.
