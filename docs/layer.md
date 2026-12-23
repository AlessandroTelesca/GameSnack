# The desktop layer: surfaces, input and keyboard focus

Measured and tested with niri 26.04 and Quickshell 0.2.1.

## Surfaces

| Namespace | Exists | Size | Input | Keyboard interactivity |
|---|---|---|---|---|
| `gamesnack` | while the configured output is connected | the output, minus what bars reserve | the cards only | always `none` |
| `gamesnack-keys` | only during navigation mode | 1 x 1, top left | none | `on-demand` when asked for, `exclusive` in automatic mode |

Both are layer-shell surfaces on the bottom layer with exclusive zone 0. There
is never an xdg toplevel: GameSnack must not show up as a window in bars.

**Input mask** (`DesktopLayer.qml`): one `Region` per card, everything else
clicks through. In Quickshell 0.2.1 a `Region { item }` follows only that
item's own `x`, `y`, `width` and `height`, not those of its parents, and not
`scale`. Cards are therefore direct children of an item at the window origin
and are moved and resized, never transformed.

## Keyboard focus

At rest GameSnack has no keyboard focus, and clicking a card takes none.

Navigation mode is either asked for (`gamesnack nav`) or turns itself on, see
[Automatic mode](#automatic-mode). Asked for, in order:

1. `gamesnack nav` sets `navActive`.
2. `OutputFocus.qml` asks niri for the focused output. If it is not the
   configured one, it runs `niri msg action focus-monitor` first, because niri
   only gives the keyboard to surfaces on the active output. niri moves the
   mouse pointer to that output when it does. If niri cannot be asked or fails,
   one line is logged and the next step is taken anyway.
3. `gamesnack-keys` is mapped. niri gives on-demand focus to a newly mapped
   surface, so the keys arrive without a click.
4. Until the mode ends, the events of `Niri.qml` are watched for another window
   or workspace.

It ends on:

| Cause | How it is noticed | Previous output |
|---|---|---|
| Escape, `nav off` | key, IPC | focused again |
| no focus within 1 s (fullscreen window, overview) | timer, one log line | focused again |
| Enter, pressing a card | key, pointer | stay |
| click elsewhere, new window, most focus key bindings, output or workspace change | the key surface loses the keyboard | stay |
| window focused by an action that leaves the keyboard where it is | event stream | stay |
| configured output gone or changed in the settings | settings, screens | stay |

## Automatic mode

While GameSnack's output is the focused one and shows a workspace without
windows, navigation mode is on without being asked for. `AutoNav.qml` decides
that from niri's event stream and the `autoNavigation` setting (default
`true`). It **never moves the focus**: it makes no `niri msg` call, so with the
user on another output nothing happens. It also works at start-up.

The difference is the key surface, which asks for `exclusive` focus. On the
bottom layer niri honours that only while no window has the focus, which is the
condition of the mode, and it does the rest by itself:

- a window that opens or is focused gets the keyboard at once;
- a launcher, notification centre or other surface on a higher layer, exclusive
  or on-demand, gets the keyboard while it is there, and GameSnack gets it back
  when it is gone. The key surface stays mapped meanwhile and nothing is
  re-grabbed;
- in the overview the keys are niri's, and they come back afterwards;
- losing the keyboard therefore does not end the mode, and there is no 1 s
  "no focus" timeout.

| Starts it | Ends it | Stays off until |
|---|---|---|
| empty desktop at start-up | a window opens there or gets the focus | the desktop is empty again |
| last window closed or moved away | switch to a workspace with windows | the desktop is empty again |
| switch to an empty workspace | focus moves to another output | you come back |
| coming back to the output | output gone or changed in the settings | it is there and empty |
| setting switched on, event stream back | setting switched off, event stream lost | the reverse |
| | Escape, `nav off` | the desktop has been left and is empty again, or `gamesnack nav` |
| | a launch (Enter, pressing a card) | the same, or 10 s without a window |

A start waits 120 ms, so that passing over an empty workspace, or a window
closing while another opens, does nothing.

"Left" means that any part of the condition was false: a window there, another
output focused, the output or the event stream gone. Going from one empty
workspace to another does not leave the desktop. `gamesnack nav` after Escape
starts an ordinary session, as anywhere else, with its `on-demand` surface and
its ways out; if it loses the keyboard on an empty desktop, automatic mode takes
over. A session that is already on is not changed by `nav on`.

## niri's event stream

`Niri.qml` runs `niri msg --json event-stream` for as long as GameSnack does and
keeps only: per output the workspace it shows, the focused workspace, the
workspace of every window and the focused window. It offers `connected`,
`focusedOutput`, `focusedWindowId`, `isEmpty(output)` and the signals
`windowClosed`, `windowActivated` and `workspaceFocused`. When the stream ends,
everything is cleared, one line is logged and it is started again after 1, 2,
5 and then every 30 s. An explicit `nav` works without it.

## What was tried

| Way | Result |
|---|---|
| visible surface, `none` changed to `on-demand` | keys never arrive: niri grants on-demand focus on mapping or a click, not on a change |
| visible surface, `exclusive` | works on an empty workspace only: on the bottom layer niri honours it only without windows (which automatic mode now uses, on the key surface) |
| visible surface `on-demand`, unmapped and mapped again | keys arrive, but **all cards blink**: the surface is destroyed and recreated, about 14 ms without a buffer at 60 Hz, blank in 53 of 651 screen captures over 30 switches |
| separate tiny surface, mapped for the mode (**chosen**) | keys arrive, visible surface untouched: 0 of 651 and 0 of 652 captures differ over 30 switches |

## Do not change carelessly

- The visible surface stays at `none`. Giving it any other value lets a click
  on a card take the keyboard from the window the user is typing in.
- **Pressing** a card activates it during navigation mode, releasing it at
  rest. The press makes niri take the keyboard away, on which Qt cancels the
  click: one held for more than an instant never completes.
- The window watch is needed for a session asked for. Some niri actions, from a
  key binding or its IPC (`focus-window`, `focus-window-previous`, switching
  between floating and tiling), make another window active and leave the
  keyboard on the layer surface. Without the watch navigation mode would survive
  them. (Focusing the window that is already active changes nothing and is not
  noticed.) niri reporting the workspace of the configured output as focused
  after `focus-monitor` must not count.
- Automatic mode must not start through `OutputFocus.qml`: the user may be gone
  to the other output by the time niri answers, and would be pulled back.
- Automatic mode is told apart from a launch by how it ends: `navEnded` with
  `goBack` false and not caused by `AutoNav.drop()` counts as a launch. Ends
  which the user did not choose must go through `drop()`.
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
  ends a session asked for. The card is still selected, and a click activates
  it.
- At rest nothing is drawn: over 10 s no frames, no Wayland messages and less
  than 10 ms of CPU time, the event stream included. The same with navigation
  mode on, asked for or automatic.
- In automatic mode navigation mode is on whenever the desktop is empty, so a
  card activates on the press there.
- A click which gives an on-demand surface the keyboard, a bar for instance,
  keeps it from GameSnack until you click elsewhere or that surface goes.
- A surface that niri is not showing gets about one frame callback a second,
  and Mesa then stalls the drawing thread while it waits. In the nested tests
  this delayed keys for long enough to fail them; they run with `vblank_mode=0`.

## Testing

`tests/run.sh` runs everything in a nested niri: `tests/shell/` has the layer,
focus, pointer, output and automatic mode tests. They run with `autoNavigation`
off unless they switch it on. The pointer is `tests/nested/vpointer.c`
(`zwlr_virtual_pointer_v1`); `tests/shell/probe` is a window that logs what it
gets, and `tests/shell/floor` a background surface that proves click-through.
The nested niri has one output, so `output.test.sh` and `auto.test.sh` stand a
fake `niri` in GameSnack's `PATH`.

`wtype` gives every call its own keymap, on the same key codes, and niri does
not send a keymap again that is equal to the last one. A surface that has just
got the keyboard then reads a `Right` as `Escape`; `press` in `lib.sh` avoids
that with a spare key.

Only a session with two monitors can confirm:

- `nav` from the other monitor really moves niri's focus, takes the keys, and
  Escape brings focus and pointer back;
- automatic mode comes on when the focus moves to the empty desktop, by key
  binding and by pointer, goes off when it moves to the other monitor, and never
  comes on or moves anything while you work there;
- the behaviour next to the real DMS bar, its popups and notifications, the DMS
  launcher and the lock screen: that they get the keys and GameSnack gets them
  back;
- that no blink is visible at the monitor's real refresh rate.
