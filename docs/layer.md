# The desktop layer: surfaces, input, keyboard focus, the library and state

Measured and tested with niri 26.04 and Quickshell 0.2.1.

## Surfaces

| Namespace | Exists | Size | Input | Keyboard interactivity |
|---|---|---|---|---|
| `gamesnack` | while the configured output is connected, unless [put away](#put-away) | the output, minus what bars reserve | the visible covers and controls, or the [settings page](#the-settings-page) alone | always `none` |
| `gamesnack-keys` | only during navigation mode | 1 x 1, top left | none | `on-demand` when asked for, `exclusive` in automatic mode |
| `gamesnack-handle` | while [put away](#put-away), on the configured output | 20 px wide at the right edge, about a tenth of the height | all of it | always `none` |

All are layer-shell surfaces on the bottom layer with exclusive zone 0. There
is never an xdg toplevel: GameSnack must not show up as a window in bars.

**Input mask** (`DesktopLayer.qml`): one `Region` for each item of
`Shelf.hitItems`, everything else clicks through: every visible cover, the play
button, the button for the facts, the search button or the search field, each
category and the two arrows, the gear and the arrow beside it, the panel with the
facts and the message about a hidden game. While the settings page is open the
mask is its panel and nothing else. In Quickshell 0.2.1 a `Region { item }` follows only that item's
own `x`, `y`, `width` and `height`, not those of its parents, and not `scale`.
All of these are therefore direct children of an item at the window origin (the
`Shelf`, or the `CategoryBar` which fills it) and are moved and resized, never
transformed. The regions sit at the target geometry at once; only what is drawn
follows with an animation.

**Hover** selects only once the pointer has moved on a card. Where it enters one
counts as where it rests, because the card may have come under a resting pointer:
at start-up, or when the list changes.

## What is on screen

From the bottom: the row of covers, above it the category bar, then the play
button with the button for the facts, then logo or title and one line of facts.
Sizes follow the window, those of the covers also `cardSize` and
`selectedSize` (see [Settings](#settings-settingsjson)).

With `cardPosition` at `top` the covers are at the upper edge. From the top: the
category bar, the line which tells where the row is, the covers, then logo or
title and facts, then the buttons; the hints stay at the bottom edge. See
`cardPosition` under
[Settings](#settings-settingsjson).

| Control | |
|---|---|
| Category bar | the search button, then one chip for each entry of `Session.categories` with its count, the current one marked. A click selects, the wheel over it steps. If not all fit, two arrows step round and the bar scrolls so that the current one is in sight. Without a real choice (`All` alone, or `All` and one source with the same games) only the search button is shown |
| Search field | takes the place of the bar while the field is open or a search is on; `×` clears and closes. Its text comes from the key surface |
| Facts (`i`, or `I`) | title, source, last played (date), playtime, starts from GameSnack if any, and buttons for favorite and hide (D16). It follows the selection. Right of the facts line; in a narrow or portrait window in its place. Where a low window cuts its height, the title takes one line and all moves closer, so that the buttons stay whole |
| Favorite mark | a star on the cover and before the facts line |
| Hidden | a message with `Undo`, `All hidden` (if there is room) and `×`, in the row of the bar if there is room, else at the top, for 20 s after the last change to it. Several hidden games come back one by one. `All hidden` opens the list in the [settings page](#the-settings-page), which afterwards is the only way to bring a game back |
| Could not start | after a [start which failed](#the-library-scanning-and-launching): `Could not start <title>`, the reason under it and `×`, where the message about hiding goes, for 10 s |
| Settings | the gear in the row of the bar, left of the arrow, also with no games |
| Put away | the arrow pointing right, outermost in the row of the bar, beside the gear and of its size: [puts GameSnack away](#put-away) |
| Starting | while `launchingId` is set, its cover is dimmed and says `Starting…`, and so does the play button while that game is selected. Nothing moves |
| Hints | one line under the row with the main keys of the state, only in navigation mode; with the buttons of a pad instead while the last input came from one (`Session.padActive`), named by the map in effect. What does not fit is left out. It takes no pointer |

A logo is cut down to what there is to see in it. Steam's logos are made for a
light or a dark background, so parts which the dark behind them would swallow are
drawn once more in the colour of the text (`ui/Logo.qml`). Where the design is
light, it is the near-white, cream and pale grey parts which are lost, and are
drawn dark. The logo is looked at
once when it is shown, on a copy 256 pixels wide. What hangs together and is to
85% nearly black, dark grey or navy (under 2:1 against the dark, of little
colour) is lost; if that is at least 2% of what is drawn, it is made light. Dark
outlines, shadows and backings hang together with something light and stay, as do
colours. The answer is there before the logo is first drawn; it takes a few
milliseconds and no frames at rest.

## Put away

The arrow beside the gear, or `gamesnack hide`, puts all of GameSnack away: it
slides out to the right, and the wallpaper is left with a thin grey bar at the
right edge (`Handle.qml`). A click on that brings it back from the right.
`gamesnack show` does the same and `gamesnack toggle` one or the other. `nav on`,
`nav toggle` and `settings` bring it back first and then do what was asked;
`nav off` does not. It is kept in [`state.json`](#state-statejson), so a
restart, a login or a crash brings back what there was: started while put away,
GameSnack maps the handle alone, never the shelf. `status` says `"hidden": true`,
and `visible` is `false`.

**The bar** is 5 px wide, 3 px off the edge, 9% of the screen's height long with
its middle at 15% of it, grey with a dark rim, lighter under the pointer. Its
surface takes the pointer 20 px from the very edge and 12 px above and below the
bar; all else goes through. Like the shelf it stays clear of what bars reserve,
so beside a bar at the right edge it stands left of that.

**The slide** takes as long as a crossfade, 280 ms; with `animations` off there
is none. It moves by the clock (a `FrameAnimation`), and on the way back only
once the new surface has drawn: while a surface draws its first frames Qt's own
animations and timers run ahead, and the slide was over within 15 ms. While on
the way it takes no input; turned round it goes on from where it is. The surface
of the shelf is destroyed once it is out, and its pictures with it.

**While put away** there is no `gamesnack` and no `gamesnack-keys` surface, no
navigation mode, automatic or asked for, and no pad helper. Nothing is drawn.
The library is scanned and art is fetched as ever. Putting away closes the
settings page, the search and the facts. `gamesnack hide` ends navigation mode
like `nav off`, so the focus goes back to where `nav` fetched it from; the arrow
leaves it where it is. A monitor on trial is given up after its time as usual.

A **game** which is starting goes on starting. A `Could not start` message is
kept, and its time does not run: it is there for its 10 s when GameSnack is back.

**Back**, automatic mode comes on again if its conditions hold, also after an
Escape or `nav off` from before, and the pad helper is started.

## Keys

What a key does is one function of `Session.qml`; `KeyGrabber.qml` only maps.

| Key | Covers | With the facts open | In the search field |
|---|---|---|---|
| Left, Right | previous, next game | same | move the cursor |
| Shift+Left, Right | in Favorites: move the game | same | select text |
| Up, Down | previous, next category, round both ends | same | previous, next result |
| Home, End | first, last game | same | cursor to the start, end |
| Page Up, Page Down | a row back, on | same | same |
| Enter | play | play | leave the field, keep the results |
| Escape | clear a search, else leave the mode | close the panel | clear and close the field |
| `F` | favorite on, off | same | text |
| `I` | open the facts | close them | text |
| `H` | nothing | hide the game | text |
| `U`, Ctrl+Z | bring back the last hidden game | same | `U` is text, Ctrl+Z undoes typing |
| Ctrl+F, `/` | open the search field | same | `/` is text, Ctrl+F does nothing |
| `S` | open the [settings page](#the-settings-page) | same | text |
| Ctrl+, | open the settings page | same | same |

- After Enter in the field, the results behave as a list of their own: the keys
  of "Covers" apply, Ctrl+F or `/` opens the field again with the text, and Up
  or Down end the search by choosing a category. Enter on an empty field just
  closes it.
- Escape closes one thing at a time: the field, then the panel, then results,
  and only then the mode.
- Enter, Escape, `F`, `I`, `H`, `U`, `S`, Ctrl+F and `/` ignore auto-repeat: a
  held key does not go on to the next thing.
- Any search text, Backspace, Delete, Ctrl+A, Ctrl+Backspace, the clipboard,
  Shift, dead keys, compose and input methods are those of a Qt `TextInput`,
  which lives in the key surface and is never seen. The shelf shows its text,
  cursor, selection and what an input method is composing. Its cursor is kept
  invisible, so that nothing blinks there, and the shown one does not blink.

A controller calls these (see [Gamepads](#gamepads)); they work at rest too:

| Function of `Session` | As the key |
|---|---|
| `left()`, `right()`, `up()`, `down()` | arrows (in the field `up`/`down` choose among results) |
| `first()`, `last()`, `page(step)` | Home, End, Page |
| `nextCategory(step)` | shoulder buttons |
| `accept()` | Enter |
| `back()` | Escape; at rest it closes what a click has opened |
| `favorite()`, `toggleDetails()`, `hide()`, `undoHide()` | `F`, `I`, `H`, `U` |
| `reorder(step)` | Shift+Left, Right |
| `openSearch()`, `closeSearch()` | Ctrl+F, `/` (turns navigation mode on; there is no on-screen keyboard) |
| `openSettings(section)`, `closeSettings()` | `S`, Ctrl+, (turns navigation mode on) |

`searching`, `detailsOpen`, `navActive` and `undoable` tell the state. `hide()`
itself does not ask for the facts to be open; the `H` key does.

## Keyboard focus

At rest GameSnack has no keyboard focus, and clicking a cover or a control takes
none. The search button and the field are the exception by design: typing needs
the keyboard, so they turn navigation mode on, as `gamesnack nav on` does.

### A click on a control during navigation mode

The visible surface takes no keyboard, so a click on it makes niri take the
keyboard away from an on-demand key surface, and Qt cancels the click. Hence

- every control acts on the **press** while navigation mode is on, and on the
  release at rest;
- a control which does not end the mode emits `Session.keysTaken()`, on which
  `KeyGrabber` unmaps and maps its surface again (on the settings page without
  navigation mode it starts the mode, see [the settings page](#the-settings-page)). niri gives on-demand focus to
  a newly mapped surface, so the keys are back and the mode goes on. Should they
  not come, the usual 1 s timeout ends the mode. A cover or the play button does
  this only if nothing was started.

A click beside the controls goes to what is below and ends a session asked for,
as before. In automatic mode the exclusive surface keeps the keyboard anyway,
and nothing is remapped.

Navigation mode is either asked for (`gamesnack nav`) or turns itself on, see
[Automatic mode](#automatic-mode). Asked for, in order:

1. `gamesnack nav` sets `navActive`.
2. `OutputFocus.qml` asks the compositor's [adapter](#compositors) for the
   focused output. If it is not the configured one, it makes that one focused
   first (on niri `niri msg action focus-monitor`), because niri only gives the
   keyboard to surfaces on the active output. niri moves the mouse pointer to
   that output when it does. If niri cannot be asked or fails, one line is logged
   and the next step is taken anyway. Without an adapter for the compositor, the
   next step is taken at once.
3. `gamesnack-keys` is mapped. niri gives on-demand focus to a newly mapped
   surface, so the keys arrive without a click.
4. Until the mode ends, the adapter's events (`compositor/Niri.qml`) are
   watched for another window or workspace.

It ends on:

| Cause | How it is noticed | Previous output |
|---|---|---|
| Escape (after closing what is open), `nav off` | key, IPC | focused again |
| no focus within 1 s (fullscreen window, overview) | timer, one log line | focused again |
| a launch: Enter, pressing a cover or the play button | key, pointer | stay |
| click elsewhere, new window, most focus key bindings, output or workspace change | the key surface loses the keyboard | stay |
| window focused by an action that leaves the keyboard where it is | event stream | stay |
| configured output gone or changed in the settings | settings, screens | stay |
| GameSnack [put away](#put-away) | arrow, IPC, state file | arrow: stay; `gamesnack hide`: focused again |

Whenever the mode ends, for whatever cause, the search field and the facts
close and the **search is cleared**: without the keyboard nothing can edit it,
and a shelf which shows only results looks as if games were gone. After a launch
the results stay until the game's window is there (or the launch has failed or
15 s have passed), so that nothing moves meanwhile; `nav` in that time keeps
them.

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
| empty desktop at start-up, or GameSnack back from being [put away](#put-away) | a window opens there or gets the focus | the desktop is empty again |
| last window closed or moved away | switch to a workspace with windows | the desktop is empty again |
| switch to an empty workspace | focus moves to another output | you come back |
| coming back to the output | output gone or changed in the settings, GameSnack put away | it is there and empty |
| setting switched on, event stream back | setting switched off (on the settings page: once it is closed, or the desktop is left), event stream lost | the reverse |
| | Escape, `nav off` | the desktop has been left and is empty again, `gamesnack nav`, or guide or start of a [gamepad](#gamepads) |
| | a launch (Enter, pressing a cover or the play button) | the desktop has been left, the launch has failed, or 15 s without a new window |

A start waits 120 ms, so that passing over an empty workspace, or a window
closing while another opens, does nothing.

"Left" means that any part of the condition was false: a window there, another
output focused, the output or the event stream gone. Going from one empty
workspace to another does not leave the desktop. `gamesnack nav` after Escape
starts an ordinary session, as anywhere else, with its `on-demand` surface and
its ways out; if it loses the keyboard on an empty desktop, automatic mode takes
over. A session that is already on is not changed by `nav on`.

After a launch the mode is held off for as long as the game is on its way
(`Session.launchingId`), also when the launch was a click at rest. A new window
ends that, and normally the desktop is then not empty anyway. When a game takes
longer than 15 s the mode comes back while there is nothing to see yet. That
cannot take the keyboard from the game: niri honours `exclusive` focus on the
bottom layer only while no window has the focus, so the window gets the keys
when it opens (tested).

## Gamepads

`Controller.qml` runs `build/gamesnack-pad` (protocol: the head of
`native/gamesnack-pad.c`; `GAMESNACK_PAD` names another program) and turns its
lines into the functions of `Session`. The helper reads the pads during games as
well, so it is guarded twice.

### When it runs: the gate

All of these, or the helper is not running and whatever it still says is
dropped, checked again for every line:

- GameSnack's surface is shown (the configured output is there, and it is not
  [put away](#put-away));
- niri's event stream is connected;
- no window has the focus, or navigation mode is on;
- no launch is on its way (`launchingId`).

It is started 150 ms after the gate has opened, so that windows opening and
closing in series start nothing, and stopped at once (TERM, KILL after 2 s).
What is held when it starts does nothing until let go.

### When a button acts

No focused window is not enough: that is also so on a lock screen and while a
launcher holds the keyboard. A button acts only while the gate is open, **and**
navigation mode is on, **and** GameSnack's key surface has the keyboard
(`Window.active` in `KeyGrabber.qml`), **and** no window has the focus.

Outside navigation mode `guide` and `start` alone ask for it, as
`gamesnack nav on` does, and the press is used up; `start` has the settings page
opened as well. That also needs the focused
output to show no window: with a window there, no focused window means that
another surface has the keyboard. From the empty desktop of another output the
focus moves over, as `nav` moves it; no other button ever does that. Asking
lifts the hold of Escape or `nav off`. If the keyboard never comes (a lock
screen, an exclusive popup) the mode ends after 1 s and the hold is back.

`repeat` acts only while the `press` that began it has acted: a direction held
since before the keyboard came back does nothing until pressed again.

niri's news of a new window and a line of the helper come by different pipes.
What starts a game or takes the keyboard (A on the covers, guide, start)
therefore waits 100 ms and looks again.

### Buttons

`Controller.buttons` maps a button to the name of an action, `actions` says what
each does. The map is the defaults below with the differences of `buttons` in
[`settings.json`](#settings-settingsjson); a change releases what is held. The
d-pad (and with it the left stick) is fixed, and at least one button each has
to do `accept`, `back` and `settings`: without them nothing could be started or
left, or the mapping undone, with the pad. `""` makes a button do nothing. The
page's [Controller](#controller) section changes the map by pressing buttons.

| Button | Action | Covers | With the facts open | Search field | Results of a search |
|---|---|---|---|---|---|
| D-pad, left stick: left, right | `left`, `right` | previous, next game | same | previous, next result | previous, next game |
| up, down | `up`, `down` | previous, next category | same | previous, next result | category, ends the search |
| LB, RB | `previousCategory`, `nextCategory` | previous, next category | same | nothing | category, ends the search |
| A | `accept` | play | play | keep the results | play |
| B | `back` | see below | close the panel | clear and close | clear the search |
| X | `details` | open the facts | close them | nothing | open the facts |
| Y | `favorite` | favorite on, off | same | nothing | favorite on, off |
| Start | `settings` | open the [settings page](#the-settings-page) | same | same | same |
| Guide | `nav` | asks for navigation mode | | | |
| Back (Select) | none | nothing | | | |

Only directions repeat. There is no button for hiding a game.

**B with nothing open** leaves navigation mode, like Escape, if the mode was
asked for, by the pad or otherwise. In automatic mode it does nothing: the
desktop is empty, there is nothing to go back to, and leaving would only make
the pad dead until guide or start.

`Session.padActive` (the last input came from a pad; a key or a moving pointer
ends that) switches the hints to the pad's buttons. `Session.padCount` is the
number of pads as last heard; the helper does not run during games.

The [settings page](#the-settings-page) takes the buttons while it is open.

### When the helper fails

| Situation | What happens |
|---|---|
| not built, or cannot be run (exit status 126, 127) | one info line, no further attempt until GameSnack restarts |
| ends, is not ready within 10 s, or says more than 200 lines a second or 200 characters without a line break | killed if need be, started again after 1, 2, 5 and then every 30 s while the gate is open; one line until it has lasted 30 s |

It runs under `setpriv --pdeathsig`, as it inherits the lock of
`gamesnack run`. `gamesnack-debug pad` tells `running`, `ready`, `gate`,
`mayAct`, `keyboard`, `count`, `active` and more.

### Limits

- A pad does not count as input for the compositor: an idle daemon may blank or
  lock the screen while one browses, and A still acts while the monitors are
  merely powered off.
- "The desktop has the focus" is niri's word. A game which reads the pad without
  having the focus (on another monitor, with the pointer or keyboard moved to the
  empty desktop) also moves GameSnack, and A there starts a game.
- GameSnack only reads the pad; whatever else listens to it, such as Steam on
  its guide button, reacts too.

## The settings page

A panel on the `gamesnack` surface (`ui/SettingsPage.qml`, loaded only while it
is open), never a window. At the right of a wide window; in a tall one it stands
on the covers, or hangs below them where they are at the top. The shelf stays in sight around it, so that the sizes
of the covers and the wallpaper show as they change. The page is as wide as its sections need to
stand on one line, where the window has that room; in the design `classic` they
wrap. While it is open the shelf takes no key, button
or click, and shows no facts, message or hints of its own.

**Ways in:** the gear, `S` or Ctrl+, in navigation mode, Start on a pad,
`All hidden` in the message about a hidden game, and `gamesnack settings` (IPC
`openSettings`). All of them turn navigation mode on where needed.

**Hotkeys** (the Behavior section) are the compositor's. `Hotkeys.qml` runs
`backend/hotkeys.sh`, which can do this for niri and Mango and holds all that
knows their configs ([Mango's below](#hotkeys-in-mangos-config)). On niri the
binds go to
`gamesnack.kdl` beside niri's config, and the one include line is added at the
top of the config, once, after `ui/PaneInclude.qml` has asked. At the top, so
that whatever the user binds comes later and wins: niri lets the later of two
binds of a combination across includes win, without an error. Both files are
checked by `niri validate` before they take their place. While a row waits for
its keys, `Session.keyWanted` is set and `KeyGrabber` hands every press to
`Session.keyTaken` with its scan code, from which the script makes the XKB name
niri matches: the one of the key without Shift.

**Ways out:** Escape and B close one thing at a time (the sub-page, then the
page); `×`, Start and Ctrl+, close the page. The shelf is then as it was, with
the facts, the search and the selection. Navigation mode stays on. Besides
these only `nav off`, `gamesnack hide` and the output gone or changed close it
(a monitor trial then opens it again, see below).

**The page and the keyboard** are apart: `Session.settingsOpen` does not follow
`navActive`. When navigation mode ends for any other reason (a window, a click
elsewhere, another monitor or workspace), only the keys go. The page stays with
its section, sub-page, scroll position, focused row and what was typed, and the
text cursor. Meanwhile it shows no focus ring and no caret, its hint line says
`Click to continue`, the pointer does not move the focus, a gamepad button being
waited for is given up, and no key reaches it. A press on any of it but `×`
emits `Session.keysTaken()`, which starts navigation mode again (`Session`); so
do `gamesnack nav on` and `gamesnack settings`, and automatic mode on the empty
desktop. `×` closes without fetching the keyboard.

Sections: **Display** (monitor, design and its light, the two sizes of the
covers, how much of the wallpaper shows, animations), **Behavior**
(`autoNavigation`), **Launchers** (on or off, with
the number of games shown and hidden), [**Your games**](#your-games), **Hidden
games** (`Show again`), **Online pictures** (on or off, and the key for
SteamGridDB), [**Controller**](#controller) (what the gamepad's buttons do).

The user reads "pictures" everywhere; the code and the files say art as well.
The category of the own games is `manual` inside and `Your games` on screen; the
facts of such a game say `Added by you`.

| Key | Pad | On the page |
|---|---|---|
| Up, Down, Tab, Shift+Tab | d-pad, left stick | the row or the tabs above, below |
| Left, Right | left, right | a step of a slider, a switch off or on, on the tabs another section |
| Enter | A | toggle, choose, open; save in a form and in the key's field |
| Delete, Backspace | X | the row's setting back to its default, as its `Reset` button does; in a field they delete text |
| | LB, RB | section before, after |
| Home, End, Page Up, Page Down | | ends and pages of a long list |
| Escape | B | one step back |
| Ctrl+, | Start | close the page |

Y does nothing. Buttons follow the map in `settings.json`; the hints name them.
With the focus on the tabs, Left and Right are hinted as `Section`, and LB, RB
are not hinted a second time.
By pointer: click the tabs and rows, click or drag a slider, turn the wheel over
the tabs (sections) or the list (scrolls). The pointer takes the focus only once
it moves.

A row which is a button as a whole has a plate and a border also without the
focus. With the focus on the tabs the current one is filled, instead of the ring
which a row gets. While more of a list follows below, the end of the view fades
out and a chevron in it points down; both are still and cost no frames.

Nothing is told by colour alone. A row which waits for something has a tint of
the accent and its mark larger and heavier, unlike the focus. A warning (in a
note or below a row) has a sign before it and is heavier, and a field which it is
about has a thicker border, also without the focus.

Changes go through `Settings.change()` at once and are in effect when written;
the line at the foot says `Saved` or why not. With a file which cannot be
written, or is not valid, a line says so and the controls are greyed out.

**Automatic mode** switched off on the page: the session stays until the page is
closed, then ends; a window or another monitor ends it at once, and the page
stays.

**Another monitor** is on trial (`MonitorTrial.qml`): the page moves with
GameSnack, keys and pointer are brought along, and it asks whether to keep it,
with `Go back to <monitor>` in focus, so that pressing twice on the old monitor
keeps nothing. Without an answer it goes back after 15 s, counted from the new monitor
being in effect; also if GameSnack shows nothing there, or if the question is
left in any way. If the page was open then (or the new monitor showed nothing)
and no window has the focus, it opens again on the old one; if the page was
without the keyboard then, it opens without it. A GameSnack which is restarted
during the trial stays on the new monitor.

### Typing

The page draws its fields; what is typed goes to one of two hidden `TextInput`s
of the key surface, one field at a time, the one with the focus. So the keys,
the clipboard, dead keys and input methods are those of Qt.

| Key | In a field |
|---|---|
| Left, Right, Home, End; with Shift | move the caret; select |
| Ctrl+A, Ctrl+C, Ctrl+X, Ctrl+V, Ctrl+Z | select all, copy, cut, paste, undo |
| Up, Down, Tab, Shift+Tab | the field or row above, below |
| Enter | save the form (in the filter of the apps: to the first one) |
| Escape | one step back |

A click focuses a field. While a field has the focus, a pointer which only moves
does not take it away. Long text scrolls to keep the caret in sight; line breaks
show as `↵`. A pad cannot enter text; the forms say so.

**The key** has the masked input (password mode, up to 512 characters): the page
draws dots, `Show what is typed` draws the characters, and neither Ctrl+C nor
Ctrl+X copies it. The stored key is never read by the page, which knows only
`hasArtworkKey`. What is typed goes to `settings.sh` on stdin and nowhere else,
is not in `status`, the debug interface or a log, and is forgotten when the
field is left.

The other fields share the plain input (up to 100000 characters, as a command
may be long). Their text is in no log and not in `status`; the debug interface
(`GAMESNACK_DEBUG=1`, for the tests) reports it.

### Your games

`ui/PaneGames.qml` lists the user's own games, those of
`backend/manual.sh`, with `Add a game` first. `OwnGames.qml` runs that script,
the only writer of `games.json`: the arguments as they are, through no shell,
one run at a time, stopped after 30 s. What fails is said on the page in plain
words and the form keeps what was typed; after a change the library is scanned.

**The form** (new or `Edit`) has Name, Command, Cover, Large picture and Logo.
Name and command are required. Save sends only what was changed, so a command
which was not touched stays exactly as it is, and with nothing changed nothing
is run. For a new game Save is in sight without scrolling at 1920x1080 and
2560x1440 (`tests/ui/page.test.sh`); that is why the form's texts are short and
field rows have less around them. While a pad is the last input, the line about
what a gamepad cannot do takes the place of the one about pictures' paths.

- **Command:** one line, split by `ui/Typed.js`. Spaces, tabs and line breaks
  part the arguments. `'…'` keeps everything in it; `"…"` too, but for `\"` and
  `\\`; `\` outside quotes keeps the next character. An argument which begins
  with an unquoted `~/` begins in the home folder. There are no variables,
  patterns, pipes or anything else of a shell. An unclosed quote is an error. A
  saved command is shown quoted so that it splits back into the same arguments.
- **Pictures:** the path of a PNG, JPEG or WebP file of up to 30 MiB, `~/…`, or
  a `file://` address (percent-decoded, the first line of what is pasted). A
  relative path is refused. `manual.sh` keeps a copy; the file named is only
  read. The copy's name is a hash, which says nothing, so a picture field never
  shows it: it is empty, with the placeholder `Your picture is set`, and an
  empty field (untouched, or emptied again) is not sent. A picture which is set
  has a row below its field, `Remove your cover` (large picture, logo), which
  removes it at once (`edit ID --cover ""`) and leaves the form as it was.

**Choose an installed app** (top of the form for a new game) lists the desktop
entries which menus show, as Quickshell reads them, by name, with a field which
filters by name and generic name. Choosing one adds it at once
(`add --desktop <id>.desktop`).

**Left unsaved:** what was typed into a form is kept in memory however the form
is left (Escape, B, `×`, Start, another section by the pointer, `nav off`, a
window), until `Save` or `Cancel`, which is called `Discard changes` while there
is something to discard, or until GameSnack ends. The row in the list says
`Not saved`.

**Remove** (when editing) asks once, with `Keep it` in focus. Only the entry in
GameSnack goes, not the game.

**Pictures of other games:** `Pictures for <title>` is there for the game which
was selected on the shelf when the page was opened, if it is not one of the
user's own. A picture set there takes the place of the launcher's own or a
downloaded one (`manual.sh art`); the fields and the `Remove your …` rows are
as in the form above, and removing (`art ID cover --clear`) brings that back.
Until the scan after a change is over, the shelf may still name a picture which
is gone, and falls back as for a missing one.

### Controller

One row per action (`Play / choose`, `Back`, `Details`, `Favorite`, `Previous
category`, `Next category`, `Settings`, `Navigation mode`) with the button or
buttons which do it, `None` if none does, and `Reset all buttons`. The d-pad and
left stick are fixed. `Navigation mode` says what it is for: its button, as that
of `Settings`, brings the controls up on an empty desktop.

**Changing:** choose an action's row (`Change`), then press the button which is
to do it. If another action loses that button, it gets the one which the chosen
action had, so two change places; both go to `settings.json` as one patch, and
the row says what happened (`Details is now on Y. Favorite moved to X.`) until
the section is left. A change which would leave `accept`, `back` or
`settings` without a button is refused. `Reset` on a row puts the action back on
its default button in the same way.

**The wait** takes every button as the answer, B and Start too; only the d-pad
is refused, and the wait goes on. The press which opened it is not taken, and
the one which answers does nothing else, held or released. It ends without a
change on Escape, `Cancel`, after 10 s, when the focus moves to another row,
when the page closes, navigation mode ends or GameSnack loses the keyboard, and
when the last pad is unplugged. Without a pad the row says so at once. A button
which another program takes (Steam may take Guide) is never seen: the 10 s
cover that.

In `Controller.qml`: while `capturing`, a press which may act emits
`captured(name)`, with the raw button name, instead of doing anything.

### Adding to the page

A section or sub-page is a `ui/Pane.qml`: a `key`, a `title`, `ids` (the rows in
order) and `row(id)`, which describes each. The kinds of row are listed at the
top of `Pane.qml`; `SettingsRow.qml` draws them, and keys, pad, pointer,
scrolling and hints follow from the kind.

- **A section:** add the Pane to `sections` in `SettingsPage.qml`; its tab is
  made from `title` and `note`.
- **A sub-page:** make the Pane with `page`, and call `page.open(it)` from the
  `activate()` of a button row. `opened()` and `closed()` are called, Escape,
  B and `‹ Back` close it.
- **A list:** make `ids` from the data, with ids which stay what they are while
  a row lasts (`game:<id>`). If the focused row goes, the one in its place gets
  the focus. Give an empty list a `note` row.
- **A text field:** a `{kind: "field", value, store, activate}` row. The page
  starts the entry when the row gets the focus, `store(text)` gets every change,
  and Enter calls `activate()`. A field which must be masked is begun by its
  pane instead, as `PaneKey.qml` does with `session.beginEntry(…, true)`.
- **A wait:** set `waiting` while the pane waits for something; `cancel()` has
  to end it. For a wait for keys, set `waitsForKey` too and
  `session.keyWanted`, and take them from `session.keyTaken`. Escape, moving on and closing the page call it. Mark the row which
  waits with `lit`.
- **A change of the own games:** `page.expect(page.own.run(steps, form), pane,
  word)`; then the pane's `done(reply)` or `broke(message)` is called.

## Designs

`design` of the settings picks how everything looks: `dms` unless it says
`classic` or `modern`. It takes effect at once: what is drawn binds to `Theme`, and nothing
is loaded anew. Keys, pointer, pad, input mask and focus are the same in all of
them.

At the start no surface is made before the settings are read and, for `dms`,
the files of DankMaterialShell too (`lookReady` in `shell.qml`), so that the
first frame is already in the right design and colours.

`ui/Design.qml` holds what a design may change, and as it stands is `classic`,
the base of the others:
colours, the font and its weights and sizes, the radius of each kind of thing,
the geometry of the covers, chips, buttons, switches, sliders, fields and rows.
`Theme.style` is the design in effect; the common colours and weights are
repeated in `Theme`.

**Another design** is a file `ui/<Name>Design.qml` with a `Design` at its root
which sets the properties and redeclares the functions it does differently. It
must not use `Theme`. Then: an instance and a case of `style` in `Theme.qml`, its
name in `designs` of `Settings.qml` and of `settings.sh` (with the message
there), an option in `PaneDisplay.qml`, and the docs and tests.

| For | |
|---|---|
| colours | all are properties; with alpha for what is see-through. `light` says that the ink is dark, which `Logo.qml` and the generated covers follow |
| shapes | `radius(role, height, textSize)`, `coverRadius`, `chipFill`, `chipInk`, `chipEdge` and the sizes of switch, slider and field |
| sizes of covers | `coverScale(offset)`, a factor for the cover that many places from the selected one, of the plain size which the settings give it (`selectedSize` for 0, `cardSize` for the others). The row is laid out from it, and takes as many covers as fit, at most `coverPlaces`. In the design the selected one (0) has to be the largest, and 1 the largest of the others: the focus ring, the height of the row and the room above it follow from these. Covers have the shape `coverAspect`, widened by `coverStretch(offset)` |
| the row | `coverGap`, `coverLift` (0 stands on the floor, 1 lifts the small ones to the top of the selected one), `coverFade(offset)`, `coverShade(offset)`, `coverLead` (covers kept before the selected one while keys or wheel step, -1 for scrolling only as needed), `peekOpacity`, `peekBefore` and `peekCut` (the one after the row is cut by the window's edge), `coverTilt`, `moveTime`, `hoverHold` (how far, in card widths, the pointer has to go on from where it selected before it selects again) |
| a low window | `selectedScale(height)` (instead of `coverScale(0)`), `gapLeast(height, reach)`, `barAir(height)` |
| the settings page | `tabPadding(textSize)`, `rowRingWidth(textSize)`, `rowIndent(textSize)` and the colours and paddings of rows |
| more | `wideCard` (the selected card shows `WideCover.qml` and has the decoration too, and the facts are one pane without logo and title), `frost` (panels draw `Frost.qml`), `artBlur`, `artBleeds` (the art of a tall window runs off its right edge), `wideTrack`, `factStar`, `arrowIcons` and `awayIcon` |
| buttons | `hoverLayer`, `pressLayer`, `focusLayer`, and `decoration` |

`ui/Decor.qml` lies on every chip, the play button, every close button and the
settings rows, over the fill and under the contents, in a design with `wideCard`
also on the selected card, and on the search field. It draws the state layer,
and makes the `decoration` of the design, if there is one, with a property
`button`: the Decor, with `radius`, `ink`, `hovered`, `pressed` (by the
pointer), `focused`, `calm` (its focus says what Enter does, not where the input
is: the play button, which has neither halo nor lap from it), `marked` (the
current one of several), `inset` (it is cut at its edges: a settings row, which
has a ring of its own) and `quiet` (a cover),
and a signal `flashed` for what is done without a press: Enter, the pad, a key.
A decoration may animate, but has to stand still at rest (no frames; the light
"breathe" of `modern`, which the user asks for, is the one exception), and not
move at all with `Theme.animations` off. The Decor also has `resting`: a cover
which is selected while the input is elsewhere.

**`dms`** (`ui/DmsDesign.qml`) is Material 3 as DankMaterialShell draws it: flat
surfaces of the `surface_container` family, corners from `cornerRadius`, the
current thing filled with `primary`, state layers of 8, 12 and 16% for hover,
press and focus, tabs with a line. Categories and the round buttons beside them
are pills with a 1 px `outline` edge, so that they show on any ground. Its sizes
are DMS's for a small window and up to a third larger in one 1080 high, which
is read from across a room. `Dms.qml`, made only while the design is in
effect, reads and follows the three files (see
[Designs](settings.md#designs)), and `ui/Dms.js` checks them:

- A colour must be `#rrggbb`. If one which is used is missing or not one, or
  text could not be read in them (under 4.5:1), all of that mode are replaced by
  the baseline colours of Material 3.
- Numbers are cut to their range (`cornerRadius` 0 to 32, `fontScale` 0.75 to
  1.5), others take their default. A font which is not installed is tried
  without ` Variable`, then Inter and the others.
- A file which is half written is read once more before it is given up. One
  which is not there, perhaps with its directory, is looked for every 3 s.
- One line in the log says that the colours are not used, and why.

The wallpaper behind the text may be anything, so the shade is as opaque as the
ink needs over white (dark mode) or black (light mode), at least 0.66 or 0.74,
and unlike the classic one stays behind the text at every `backdrop`. Panels
take `popupTransparency`, but no less than their text needs.

Not taken over: the ripple of a press, `buttonColorMode`, the settings for single
widgets, and the theme by name (the colours are in `dms-colors.json`).

**`modern`** (`ui/ModernDesign.qml`):

- **The row.** The selected card is wide (`ui/WideCover.qml`: the large picture
  and the logo, else the cover over a blurred copy of itself, else the generated
  ground with the title), its neighbours get smaller and darker with distance,
  and one stays before it while stepping. All of them are opaque; only the two
  which wait outside the row are faint. What is in the input mask is the cards
  where they end up: it does not move along with what is drawn. A selection by
  the pointer moves other cards under it, so it must go on by 0.4 of a card
  before the next one is selected.
- **Glass.** The wallpaper is on another surface and cannot be blurred, and is
  not captured. The panels draw a small, blurred copy of the game's picture
  (`ui/Frost.qml`) under a tint which `Colour.cover` (`ui/Colour.js`) makes as
  opaque as its text needs over white. The settings page, the facts and the
  message lie over the shelf, and have an opaque ground below all of that
  (`solid`).
- **Colour.** A `ColorQuantizer` looks at each picture once, scaled to 64
  pixels; `Colour.accent` picks a colour of it, with saturation and lightness kept
  in a range. A game without a picture gives the colour it is drawn in. It
  changes over 450 ms.
- **Light** (`ui/Light.qml`, its decoration): one lap of 0.76 s round a button's
  outline when the pointer comes onto it or the keys or the pad bring the focus to
  it (0.9 s on a card, when it is selected), of 0.44 s with a flash when it does
  something or becomes the current one. A button which comes under a resting
  pointer has none: `DesktopLayer.qml` notes when the pointer moves
  (`Design.pointerMovedAt`), and the focus which a moving or pressing pointer
  brings is no arrival of its own. A still glow stays only where the input is,
  under the pointer or with the focus; a marked chip is tinted instead
  (`chipFill`), and a settings row has its ring. Only one selection lap runs at a
  time; a press and what it does make one. The running light is a band of the
  outline in parts, four sides and four corners (`ui/LightBand.qml`), filled
  with a gradient whose ends move with it, so that it falls off in one piece
  from head to tail without a custom shader. It exists only while it runs, so at
  rest no frame is drawn, and with `Theme.animations` off there is none.
  That is `light` `"circle"`, the default. The others draw no band:
  - `"pulse"`: in the place of a lap a glow round the whole edge (an edge and
    rings, drawn once) swells twice over 1.4 s (1.6 s on a card), for a press
    once, brighter, in 0.52 s. It counts as a light as a lap does.
  - `"breathe"`: nothing on arrival. The same glow goes from full down to 18%
    and back in 3 s for as long as the thing is under the pointer or has the
    focus of the keys, and for the selected card in navigation mode or under
    the pointer. One at a time (`Theme.breather`: a button before a cover, the
    last first). Only its opacity changes, by a timer at 30 steps a second, so
    there are about 30 frames a second and no blur is made anew. It stops while
    GameSnack is put away, without animations, and while the workspace of its
    output has a window, as niri tells (`Theme.awake`).
  - `"still"`: nothing but the still glow. A press has a flash in all but this
    one.

## The library: scanning and launching

`Scanner.qml` runs `backend/scan.sh`, which writes `library.json` only if it has
changed; `Library.qml` reads the file. Scans run

| When | How soon |
|---|---|
| GameSnack starts | at once |
| a window closes | 2 s after the last close, and for this reason not more often than every 10 s; no close is forgotten |
| every 5 minutes | |
| `gamesnack refresh` | the command runs `scan.sh` itself, also without a running GameSnack; its exit status is the scan's |

A change of [`sources`](#settings-settingsjson) starts one as well.

Never two of them at once: a reason that comes up during a scan causes one more
after it. A scan that takes longer than 60 s is stopped, and killed 5 s later.
Its warnings are logged when they differ from those of the scan before, so a
drive that is not mounted is mentioned once. A scan that fails as a whole gives
one line and leaves the library as it is. If nothing changed, nothing is written
and nothing is drawn.

`Launcher.qml` starts the `launch` array of an entry as a transient systemd user
unit, one per start (`systemd-run --user`), so the game is no child of GameSnack
and in no unit of it: it outlives a restart of `gamesnack.service`, and no
compositor is asked. The arguments are untrusted: a short bash script gets them
as its arguments, never as code, and hands them on as they are (`--`, and
`--expand-environment=no`, as systemd would else replace `$NAME`). The script
expands a `~/` at the start of the first one, the program, and runs in `$HOME`,
which is also where the game starts.

| The unit | Why |
|---|---|
| `app-gamesnack-<id>-<time>-<pid>.service`, in `app.slice` | unique; the id with anything but ASCII letters and digits as `_` |
| `ExitType=cgroup` | it lasts as long as any process of it: a launcher may hand over and exit, also with an error, and what it started is left alone |
| `Type=exec` | a program which cannot be executed, such as a script without its interpreter, is reported |
| `OOMPolicy=continue` | a process the kernel kills for memory does not take the rest with it |
| `--collect` | failed units do not pile up |

The unit gets GameSnack's environment, by name, so that no value shows on a
command line. Not passed are what systemd gives GameSnack's own process
(`INVOCATION_ID`, `JOURNAL_STREAM`, `NOTIFY_SOCKET`, `SYSTEMD_EXEC_PID`,
`MANAGERPID*`, `MEMORY_PRESSURE_*`, `LISTEN_*`, `WATCHDOG_*`), Quickshell's
`QS_*` and `__QS*`, and values which are not UTF-8, which systemd does not take.
`bin/gamesnack` sets `QT_QPA_PLATFORM`; it keeps the user's own value in
`GAMESNACK_USER_QPA`, and that is what the game gets, or none. `DISPLAY`,
`XAUTHORITY`, `NIRI_SOCKET` and `MANGO_INSTANCE_SIGNATURE` are unset for the unit
if GameSnack has none: the user manager's may belong to another session.

Without `systemd-run`, or a user manager which answers within 2 s, the script
runs the program with `setsid --fork`, with the same environment and with every
inherited descriptor closed, as one of them is the lock of `gamesnack run`. The
log names the way taken. It is chosen before anything is started: a
`systemd-run` which fails or hangs is never followed by the other way, so no
game is started twice.

The script looks for the program first, with the `PATH` the game will get. Only
the program is looked at, the first word: what `env`, `flatpak run` or `steam`
are given is not.

| The program | Is refused when |
|---|---|
| a path, also from `~/` | there is no such file (`is not installed`), or it is not an executable regular file (`cannot be run`) |
| a name | GameSnack's `PATH` does not have it (`is not installed`) |

| Situation | What happens |
|---|---|
| activation | `gamesnack: activate <index>`, navigation mode ends, `gamesnack: launch <id> (<way>)` once the game has been started |
| entry without a command | one warning, nothing else changes |
| the same game again within 15 s, no new window since | `gamesnack: already starting <id>`, nothing is started; navigation mode ends all the same |
| another game meanwhile | started |
| no such program, or `systemd-run` or `setsid` failing or silent for 3 s | the start has failed: one warning, `gamesnack: cannot launch <id>: ...`, and a message |

A start which has **failed** records nothing: no `history`, no place kept, no
move into Recent. `launchingId` is cleared, so the same game may be tried again
at once, automatic mode and the pad come back as after any launch, and a search
kept for the launch ends. The message is `Could not start <title>` with
`<program> is not installed`, `<program> cannot be run`, `<program> could not be
started` or `starting <program> took too long`; title and program name (without its
directories) are shown as plain text, control characters replaced. It goes after
10 s or with `×`. The settings page lies over it and stops its time, so it is
there when the page closes. While it is shown it stands in the place of the
message about a hidden game, which returns afterwards if its 20 s are not over;
`U` works all along, and hiding another game replaces the failure. The next
start takes it away.

`Session.launchingId` is the id of the game on its way, for the UI to show: set
by the activation, `""` again when any new window opens (that of the game cannot
be told apart), the launch fails, or 15 s have passed. What becomes of a program
once it runs is not reported: one which exits at once looks like a game without a
window, and nothing is said about it. So does a script whose interpreter is
missing, if it was started without systemd.

## Settings: `settings.json`

`${XDG_CONFIG_HOME:-~/.config}/gamesnack/settings.json`. Every key may be left
out. The shell reads it (`Settings.qml`), as do `scan.sh` (`sources`) and
`artwork.sh` (the key); `backend/settings.sh` is its only writer.

| Key | Value | Default | Effect, at once |
|---|---|---|---|
| `output` | name of an output, not empty | `"DP-2"` | the surface moves; navigation mode ends and, on an empty desktop, starts there |
| `autoNavigation` | `true`, `false` | `true` | see [Automatic mode](#automatic-mode) |
| `steamGridDbKey` | letters, digits, `._~+/=-`, up to 200 | none | see [Art fetch](#art-fetch) |
| `onlineArtwork` | `true`, `false` | `true` | the same |
| `cardSize` | 0.7 to 1.5 | `1` | factor for the covers which are not selected, see below |
| `selectedSize` | 0.7 to 1.5 | as `cardSize` | factor for the selected cover |
| `outline` | 0 to 2 | `1` | factor for the ring round the selected cover, see below |
| `design` | `"dms"`, `"classic"`, `"modern"` | `"dms"` | how everything looks, see [Designs](#designs) |
| `cardPosition` | `"bottom"`, `"top"` | `"bottom"` | where the row of covers is, see below |
| `light` | `"circle"`, `"pulse"`, `"breathe"`, `"still"` | `"circle"` | in `modern`, the light round what is selected |
| `backdrop` | 0 to 1 | `0.5` | how much the pictures cover the wallpaper |
| `animations` | `true`, `false` | `true` | `false`: nothing moves or fades |
| `sources` | `{"<adapter>": false}` | all on | a launcher which is off is not scanned and its games are not listed; a change starts a scan |
| `buttons` | `{"<button>": "<action>"}`, only what differs | see [Buttons](#buttons) | what the gamepad's buttons do |

**One bad value costs only itself**: that key takes its default and one line in
the log names it, never its value. `onlineArtwork` is the exception: anything
but `true` or nothing counts as `false`, as `artwork.sh` reads it. A map with one
bad entry is bad as a whole. A file which is not a JSON object, or cannot be
read, gives all defaults and one line; for the scan it means every launcher.

- **`cardSize`** and **`selectedSize`**. Covers, ring and row follow; so does
  the number of places in the row. Each changes its own covers, but for that
  number and the gaps: those on either side of the selected cover are as wide as
  goes with its size (`selectedGap` of `Shelf.qml`), so that its ring keeps
  clear of covers which are smaller, and never narrower than the others. The
  height of the row is that of its tallest cover, so a selected one which is
  smaller stands on the floor, or in `modern` half way up, among taller ones.
  Above 1 the covers grow only as far as the facts panel still fits above the
  row, so in a low window a large value does little or nothing. Art is read for
  the larger of the two sizes.
- **`outline`** scales the ring of the selected cover and the gap inside it
  (`ringWidth` of `Theme.qml`), at least a pixel while above 0; the gaps, the
  room above the row and the line follow. At 0 neither ring nor gap nor the dark
  edge outside them is drawn, in navigation mode the cover has the hairline it
  has at rest (`bareLine`), and the glow of `pulse` and `breathe` on a cover is
  without its pale edge. Buttons and settings rows keep their rings.
- **`cardPosition`** at `top` (`turned` in `Theme.qml` and `Shelf.qml`) puts the
  categories with the gear and the arrow at the upper edge, as far from it as the
  hints are from the lower one, under them the line which tells where the row is,
  and under that the row, with room for the ring of the selected cover and for
  its glow. Covers of different heights hang from a common line, in `modern`
  around a common middle. Logo, facts and buttons stand close under the row; what
  is left over stays below them, with the art. The message of a search without a
  match is under the categories. The facts panel starts below the covers, and
  reaches up over them only where it has no room below. A message which finds no
  room beside the categories is at the bottom, right of the buttons. The sharp
  art is at the bottom and fades upwards, and the shade has its full strength
  from the row down. In a tall window the settings page hangs below the row. The
  limit on sizes above 1 is the one of `bottom`, so switching changes no size.
  Where a row leaves too little room, in either position, logo and title give
  way.
- **`backdrop`** has two halves (`Theme.qml`); the settings page shows
  `1 - backdrop` as the share of wallpaper.

  | `backdrop` | page | the sharp art and the shade | the ground behind them |
  |---|---|---|---|
  | 0 | 100% | none, and no art is read | none |
  | 0 to 0.5 | 100% to 50% | opacity `2 * backdrop` | none |
  | 0.5, the default | 50% | full: the art fades into the bare wallpaper | none |
  | 0.5 to 1 | 50% to 0% | full | opacity `2 * backdrop - 1` |
  | 1 | 0% | full | opaque: no pixel of the surface depends on the wallpaper |

  The sharp art is where it is at every value, and fades out to the left and
  downwards (upwards with the covers at the top). The **ground** (`ui/Ground.qml`) is what it fades into, over the
  whole surface: the same picture (hero, else cover), read at an eighth of the
  window's size, but at most 240 across, so that no shape of it shows again,
  then mixed 0.6 towards `#101014`, which keeps dark art from turning black,
  and blurred; for a game without either its gradient; without a game (empty
  library, a search without a match, the first start) a plain `#101014`. It is
  one layer of that small size, so that its opacity is that of the whole, and
  in a crossfade the new picture comes in over the old one, which stays opaque.
  It exists only above 0.5, so the default costs nothing more. The surface ends
  where bars reserve room: behind a translucent bar the wallpaper stays. The
  colour, and how much of the picture is mixed towards it, are the design's; so
  is the shade below, described here as the classic design has it.

  Behind the facts, title and empty-library line a shade of black at 0.6 stays
  whatever the value, which leaves about 5.3:1 over a white wallpaper (4.5:1 is
  needed); it fades out to the right over as much room as the text takes. From
  0.5 up it is the shade of the default, which fades out sooner; from 0.45 to
  0.5 the least shade fades into it. It fades out towards the top, but over the
  ground less and less, and at 1 not at all: there the upper left would stay
  pale beside it with bright art.
- **`sources`**. The adapters are `steam`, `heroic`, `lutris`, `shortcuts` and
  `manual`. An entry of one which is off is dropped, unlike that of a failing
  one, so that a game of another launcher which was joined with it shows again,
  and no art is fetched for it. Favorites, hidden marks and history stay in
  `state.json` and are back with the game. All off is an empty library, not an
  error.

### Writing: `backend/settings.sh`

```
settings.sh [--json] set        a JSON object on stdin: the keys to change
settings.sh [--json] check      whether "set" could write the file
settings.sh [--json] defaults   every key with its default, ranges, actions
```

`set` merges: `null` removes a key; in `sources` and `buttons` the entries are
merged into those stored, and one with `null` or its default is removed. So
`{"sources": {"heroic": false}}` switches one launcher off and `{"sources": {"heroic": true}}` on
again. `""` removes the key for SteamGridDB, which is stored trimmed. The change
comes on stdin, so that the key is in no argument list; no message or temporary
file holds it that others could read.

- Every value given is checked by the rules above; one bad one and nothing is
  changed. So is the map of buttons which results.
- Unknown keys in the file and the user's additions are kept. No write if
  nothing changes.
- The file is replaced atomically under a lock and is 0600 after every write,
  its directory 0700 if made here. A symlink is written through to its target,
  which keeps the link; a target which is read-only (NixOS) is left alone.
- A file which is not a JSON object is not overwritten: a copy
  `settings.json.corrupt-<time>` is made beside it (0600).

Exit status, with `{"ok": false, "warnings": [], "error": {"status", "message",
"key"}}` under `--json`: 1 cannot read or write, 64 usage, 65 bad input, 75
another change is still running, 78 the file is not valid. Success:
`{"ok": true, "warnings": [], "changed": true}`.

### For the settings page: `Settings.qml`

| Member | |
|---|---|
| `output`, `autoNavigation`, `onlineArtwork`, `design`, `light`, `cardSize`, `selectedSize`, `outline`, `cardPosition`, `backdrop`, `animations` | the values in effect |
| `selectedSizeSet` | `selectedSize` has a value of its own |
| `sources`, `sourceOn(name)` | launchers which are off are `false`; names and titles are `Session.sourceNames` |
| `buttons` | every button with its action |
| `hasArtworkKey`, `artworkAllowed` | the key itself is not there |
| `defaults`, `designs`, `lights`, `ranges`, `buttonDefaults`, `actionNames`, `fixedButtons`, `requiredActions` | the rules |
| `outputs`, `screenOf(name)` | `[{name, model}]` of the connected outputs, and the screen of one |
| `ignored`, `fileError` | keys whose values are not used; why the file as a whole is not |
| `writable`, `writeProblem`, `check()` | whether a change could be saved; call `check()` when opening the page |
| `change(patch)` | as `set` above. `false`, and `failed`, for a value which is bad by itself |
| `busy`, `error` | changes on their way; what the last one failed with |
| `saved(keys)`, `failed(keys, message)` | the changes of `change()` are in the file and in effect, or are not |

`change()` writes one at a time, and what comes within 100 ms or while a write
runs goes out together, so a slider may call it at every step. Since they go out
together, one refusal by `settings.sh` (a map of buttons with nothing to leave
with) takes the whole lot with it: send what belongs together, such as a swap
of two buttons, in one patch.

## State: `state.json`

`${XDG_DATA_HOME:-~/.local/share}/gamesnack/state.json` holds what the user has
chosen and done. Only the shell writes it (`UserState.qml`). `games.json` beside
it belongs to `backend/manual.sh`.

```json
{
 "version": 1,
 "favorites": ["steam:620"],
 "hidden": ["lutris:some-launcher"],
 "order": ["steam:620"],
 "history": {"steam:620": {"last": 1790000000, "count": 3}},
 "putAway": false
}
```

- `order` is the own order of Favorites. It is empty until a favorite is moved.
- `putAway` is `true` while GameSnack is [put away](#put-away); anything else,
  or nothing, means shown. (`hidden` is about games.)
- `history` counts the launches from GameSnack which started the program, not the
  [failed ones](#the-library-scanning-and-launching), `last` in
  seconds since 1970. Only the 500 latest games are kept.
- Ids which are not in the library stay: a drive may just be away.
- Unknown keys are written back as they were, so that the data of a newer
  version survives. So are parts of the wrong type, until GameSnack has to
  change that very part; they are ignored, with one line in the log.

The file is replaced atomically, mode 0600, in a directory made with 0700, and
only after a change. The first change is written at once; further ones within
200 ms go out together. SIGTERM ends Quickshell without warning, so that only
such a follow-up change can be lost, and no more in a crash.

| Situation | What happens |
|---|---|
| not JSON, or not an object | renamed to `state.json.corrupt-<time>` (the three latest are kept), one line; at start an empty state, while running what GameSnack knows is written again |
| empty file | an empty state |
| cannot be read | left alone, changes are kept in memory, one line |
| cannot be written | changes are kept in memory, one line of GameSnack and one of Quickshell; the next change after it can be written saves everything |
| changed from outside | read again after 300 ms, unless there are changes which are not saved; removing it empties the state |

Two GameSnacks in two sessions with the same `XDG_DATA_HOME` share the file.
Each reads what the other writes. Each writes the whole document, so a change
made within those 300 ms of the other's is overwritten: the last writer wins.
To edit the file by hand, stop GameSnack or save it in one step.

## Filters: what `Session` offers

`Session.qml` is what a UI talks to. All properties notify.

| Member | |
|---|---|
| `entries` | the games on offer, in order: library entries plus `launches`, `favorite`, `hidden`; `lastPlayed` is the later of the launcher's and our own |
| `selected`, `selectedId`, `select(i)`, `activate(i)`, `changed()` | the selection in `entries` |
| `category`, `setCategory(key)`, `nextCategory(step)` | `all`, `favorites`, `recent`, `source:<name>`, `hidden`; stepping goes round and leaves `hidden` out |
| `searching`, `detailsOpen`, `undoable`, `undoTitle` | what is open, see [Keys](#keys) |
| `categories` | `[{key, name, count}]` of those with games, `all` always; without `hidden` |
| `search`, `setSearch(text)` | see below |
| `favorites`, `isFavorite(id)`, `toggleFavorite(id)`, `move(id, step)` | |
| `hiddenGames`, `isHidden(id)`, `setHidden(id, bool)` | |

- The default order is the latest played first, then the title as the locale
  sorts it. Favorites follow `order`, those not in it after it in the default
  order. Recent is the 20 latest played.
- A **search** which is not empty shows every game that is not hidden and has
  all typed words in its title, whatever the category. Case, accents and
  apostrophes do not count. Choosing a category ends it.
- Hidden games are in no list but `hidden` and `hiddenGames`.
- A category which has no games left falls back to `all`. After a restart it is
  `all` as well.
- The selection stays on its game if that is in the new list. Otherwise it goes
  to the closest one that is, when the list itself changed, and to the first one
  when the user chose another list.
- A **launch** is recorded at once, so `lastPlayed` of the entry is right, but
  the game keeps its place: it moves when, 15 s or more after the launch, a
  window closes (and no launch is on its way), navigation mode starts or the
  library changes, or as soon as the user chooses a category or searches.
  Nothing then jumps during the launch or under the pointer.

The debug interface (`GAMESNACK_DEBUG=1`, target `gamesnack-debug`) has
`setCategory`, `nextCategory`, `setSearch`, `toggleFavorite`, `setHidden`,
`move`, `view`, `ui`, `game`, `looks`, `lights` and `report` (where everything
is) for tests and scripts. It exists only while the output does; `page` there is what is where on
the settings page. `gamesnack status` includes `hidden`, `category`, `search` and
`settings` (the page is open); `games` there counts the games shown.

## Art fetch

`ArtFetch.qml` runs `backend/artwork.sh fetch` after a scan which succeeded, if
settings.json has a `steamGridDbKey` and `onlineArtwork` is not false. The
script reads the key itself; it is in no command line and no log of the shell.

The script also reads `hidden` from `state.json`, again before every request,
and sends nothing about those games. If the file is there but cannot be read or
parsed it sends nothing and exits with 65. `ArtFetch.qml` needs to know nothing
of this; a game brought back gets its art at the next fetch.

| When | Next fetch |
|---|---|
| nothing new | not within an hour of the last one |
| the library has a game it did not have | after the next scan |
| games are left and this run got somewhere | after 60 s |
| the settings changed | after the next scan |
| a game which lacks art is shown again | at once |
| exit 69, cannot be reached or asked to wait | after 30 min or later |
| exit 75, another fetch is running | as if this one had not been |
| exit 77, key rejected | not until the settings change |
| any other failure | as usual; said once |

If something was downloaded, a scan follows and puts it into the library. The
script runs under `setpriv --pdeathsig` and gets TERM when fetching is switched
off, or after 15 minutes should it hang.

## Compositors

What GameSnack needs of a compositor is behind one interface,
`shell/compositor/Adapter.qml`. An adapter derives from it:

| Adapter | For | What it does |
|---|---|---|
| `Niri.qml` | niri | all of it, by [the event stream](#niris-event-stream) and `niri msg` |
| `Mango.qml` | Mango | all of it, by [`mmsg watch`](#mangos-event-streams) and `mmsg dispatch`; the keys of automatic mode are fetched back by `KeyReturn.qml` |
| `Generic.qml` | everything else | nothing: no window or output is known, no program is asked |

| Member | Means |
|---|---|
| `connected` | the state below is known and current |
| `focusedOutput`, `focusedWindowId` | the focused output; the window with the keyboard, or null |
| `isEmpty(output)` | the workspace shown there has no window |
| `windowOpened`, `windowClosed`, `windowActivated`, `workspaceFocused` | what has happened |
| `focusedOutputCommand()`, `parseFocusedOutput()`, `focusOutputCommand()`, `tool` | asking for and focusing an output; an empty command means it cannot be done |
| `automaticSupported`, `autoFocus` | whether navigation mode can turn itself on, and the keyboard interactivity it asks for then (`exclusive` on niri, else `on-demand`) |
| `keysHeld` | set by the shell: the key surface has the keyboard, for a compositor which still names a window as focused then |
| `keysComeBack`, `focusMayHaveMoved`, `layersCommand()`, `parseLayers()` | for a compositor which does not give the keyboard back by itself |

With `connected` false there is no automatic mode and no gamepad.

**Which one** (`Choice.js`, and the same rule in `backend/lib/compositor.sh`
for the scripts): `GAMESNACK_COMPOSITOR` if set; else niri, if `NIRI_SOCKET` is
that of the display GameSnack is on (`niri.<display>.<pid>.sock`), which also
holds for a niri nested in another session; else what `XDG_CURRENT_DESKTOP`
names (`niri`, `mango`); else by `MANGO_INSTANCE_SIGNATURE`, or a `NIRI_SOCKET`
which is not another display's. It is chosen once, at the start.

Another adapter is a file there, a line in `Compositor.qml` and its name in the
two rules.

## niri's event stream

`compositor/Niri.qml` runs `niri msg --json event-stream` for as long as GameSnack does and
keeps only: per output the workspace it shows, the focused workspace, the
workspace of every window and the focused window. It offers `connected`,
`focusedOutput`, `focusedWindowId`, `isEmpty(output)` and the signals
`windowOpened`, `windowClosed`, `windowActivated` and `workspaceFocused`. When the stream ends,
everything is cleared, one line is logged and it is started again after 1, 2,
5 and then every 30 s. An explicit `nav` works without it.

## Mango's event streams

`compositor/Mango.qml` runs `mmsg watch all-monitors` and `mmsg watch
all-clients` for as long as GameSnack does. Each line says all of it anew. A
monitor is empty when it is not in the overview (`active_tags` is then `[0]`) and
no client on it has `is_visible`: clients which are minimized, in a scratchpad or
on other tags do not. A stream which ends empties everything, is logged once and
started again, as for niri.

Mango goes on naming a window as the focused one while a layer surface has the
keys, so `focusedWindowId` is null while `keysHeld`.

**The keyboard of automatic mode** is `on-demand`: exclusive on the bottom layer
would be above windows and launchers. Mango gives such a surface the keys when it
is mapped, and takes them for a window, another surface, a tag without windows
and a config it reads again, without ever giving them back. `KeyReturn.qml`,
loaded only where `keysComeBack` is false, maps the key surface anew when
automatic mode is wanted and the keys are away. It asks `mmsg get all-layers`
first: not while a surface of the top or overlay layer is there which was not
while the keys were here (a tag switch overrides that for 1 s). An exclusive
surface and a lock screen keep the keys by themselves. Should the keys be lost at
once again and again, it waits.

## Hotkeys in Mango's config

The file is the one of `-c` of the running Mango (from `/proc`, its pid being in
the name of `MANGO_INSTANCE_SIGNATURE`), else
`~/.config/mango/config.conf`. It is walked through `source` and
`source_optional`, with `var`, to find what is bound. `gamesnack.conf` sets
`key_mode=common` for its binds and back to the mode in force after them. Mango
resolves a key's name to key codes, so a combination is also compared by the
code of the press, and `mango -p` is asked about a copy of the config which
sources the new file: it reports every pair of binds of one key, and errors by
file and line. It runs with a runtime directory of its own, so that its error log
does not touch the running Mango's.

## Left alone, crashes, the monitor, suspend

### At rest

Measured over the whole process tree (`qs`, `niri msg event-stream`,
`gamesnack-pad`) with 40 games and art, in a nested niri on a 16-core machine:

| State | CPU, of one core | Frames |
|---|---|---|
| empty desktop, automatic mode, no pad | about 0 (1 wakeup a second) | 0 |
| the same with a pad | 0.35% (the helper looks at it every 10 ms) | 0 |
| explicit navigation, facts, search, any settings section, waiting for a button, each with a pad | 0.33% to 0.44% | 0 |
| a monitor on trial, with a pad | 0.56% | 1 a second, the countdown |
| under a window, fullscreen or not; output missing; a launch waiting | 0 (no helper) | 0 |

The one exception is the light `breathe` of the design `modern`: while something
is selected and can be seen it draws about 30 frames a second, the opacity of a
picture already made. Put away, under a window, or with animations off it is 0
again. Its CPU has not been measured.

The pad was a virtual one of SDL. Memory is about 250 MiB (PSS), nearly all of
it `qs`. It does not grow with use: after 1400 steps through the shelf, 100
openings of the settings page with a form, 100 times navigation off and on and
40 scans of a changing library it was 20 MiB above the start, all of that from
the first opening of the page. A scan of an unchanged library costs about 50 ms
of CPU at 40 games and 90 ms at 300, every 5 minutes; nothing is written or
drawn.

A one-shot QML `Timer` which fires draws two frames, of nothing new, unless
another timer is running (Qt wakes its animation driver to stop it). The 5
minute timer of the scanner is always there, so this does not happen in use; it
does in tests with `GAMESNACK_NO_SCAN=1`. With `animations` off a step still
draws 6 to 9 frames: the selection, then 120 ms later the art and the facts,
each change twice because of the layered items.

### After a crash

| What ends | What happens |
|---|---|
| the shell, by a signal | exit status by the signal, no window; `niri msg`, the scan, the fetch and the pad helper end with it (`setpriv --pdeathsig`), the lock is free, games run on |
| a configuration which cannot be loaded | exit status 255, no window |
| the compositor | exit status 255; with the graphical session gone the unit stops |
| a helper alone | see [niri's event stream](#niris-event-stream), [Gamepads](#when-the-helper-fails), [scans](#the-library-scanning-and-launching) |

`state.json`, `library.json` and `settings.json` are replaced atomically, so a
crash or a full disk leaves the old file. What could not be written is kept in
memory and saved with the next change.

The unit starts it again after 1 s (`RestartSec`); from the start to the whole
shelf takes about 0.35 s, with 40 games as with 300, so it is back well within
5 s. systemd stops whatever is left of the unit before it starts it again.

`gamesnack run` sets `QS_DISABLE_CRASH_HANDLER`. A Quickshell built with its
crash handler would otherwise open a window and relaunch itself, and systemd
would see no failure. Quickshell 0.3.0 reads the variable; a 0.2.1 built with
the crash reporter has no such switch (that of Fedora is built without one).

After 5 starts within 60 s the unit is left failed: what fails five times in a
few seconds is broken, and each try costs a whole start. A later start, such as
that of the next session, works again once the minute is over. Growing delays
(`RestartSteps`) are not used: systemd counts the automatic restarts until the
unit is stopped or started by hand, however well it ran in between, so a crash
weeks later would wait the longest.

### The monitor

When the configured output goes, the surfaces go with it: nothing is left which
takes the pointer or the keyboard, navigation mode and all that was open end,
nothing is drawn elsewhere and no focus is moved. When it comes back, under the
same name, the shelf is there again, and automatic mode if the desktop is empty
and focused. A launch under way goes on waiting. Changes of mode, scale,
rotation and position are followed. Under another name it is another monitor.

A monitor on trial which goes is given up after the 15 s as usual. Should the
one it came from go during the trial, GameSnack still returns to it and is
hidden until it is back.

### Suspend and resume

QML timers go by the monotonic clock, which stands still while the computer
sleeps: every wait and watchdog goes on where it was. What is compared with the
wall clock (the hour between art fetches, the 30 minutes after SteamGridDB could
not be reached, the 15 s of a launch, the place a started game keeps, the wait
before the pad helper is started again) is over after a long sleep, once, and
is taken as over if the clock was set back, so nothing waits for a day which
passes again. Without a network yet, a fetch ends as "cannot be reached" and is
tried again, the key not counted as rejected. A locked screen has the keyboard,
so the pad does nothing.

A process stopped with `SIGSTOP` is not a suspend: the monotonic clock runs on,
and after 60 s a scan which was under way is stopped as hanging. The next one
works.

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
- **Pressing** a cover or the play button activates it during navigation mode,
  releasing it at rest. The press makes niri take the keyboard away, on which Qt cancels the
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
- Do not let a control take the pointer without acting on the press and without
  `keysTaken()`, or one click on it ends navigation mode.
- `lib.sh` types with a spare key before each call, which must not be F14: a
  text field takes that for Undo.
- Automatic mode tells a launch by how the mode ends: `navEnded` with `goBack`
  false and not caused by `AutoNav.drop()`. Ends which the user did not choose
  must go through `drop()`.
- `gamesnack run` holds a lock on a file descriptor that children inherit. A
  `niri msg` call and the script of a launch must be short-lived (there is a
  watchdog, 1 s for focus and 3 s for a launch); the event stream and the scan
  run under `setpriv --pdeathsig` so that they cannot outlive a crash. Games are
  not affected: the user manager starts them, and the script closes the
  descriptor before it starts one itself.
- A time kept from `Date.now()` may lie in the future: the clock can be set
  back. A wait which would be longer than it can be is over.
- The scanner asks `Library.qml` to read again after a change: on the very first
  start the cache directory may appear while the file watch is being set up,
  which would then miss the file.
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
- At rest nothing is drawn: no frames, no Wayland messages, the event stream
  included. The same with navigation mode on, asked for or automatic, with the
  search field, the facts or the settings page open. The one exception is the
  light `"breathe"` of `modern`, which the user chooses: about 30 frames a
  second for as long as something breathes. A scan which changes nothing
  draws nothing. (Qt draws once more some 4 s after a key surface was first
  mapped.) What it costs: [At rest](#at-rest).
- In automatic mode navigation mode is on whenever the desktop is empty, so a
  card activates on the press there.
- A click which gives an on-demand surface the keyboard, a bar for instance,
  keeps it from GameSnack until you click elsewhere or that surface goes.
- A surface that niri is not showing gets about one frame callback a second,
  and Mesa then stalls the drawing thread while it waits. In the nested tests
  this delayed keys for long enough to fail them; they run with `vblank_mode=0`.

## Testing

`tests/run.sh` runs everything in a nested niri: `tests/shell/` has the layer,
focus, keys, pointer, output, automatic mode, scanner and launch tests
(`tests/ui/controls.test.sh` has the pointer on the controls, narrow and
portrait windows and the starting sign). They run with
`autoNavigation` off unless they switch it on, and with `GAMESNACK_NO_SCAN=1`
and no adapters, so that no test reads what is installed. `XDG_CACHE_HOME`,
`XDG_DATA_HOME` and `XDG_STATE_HOME` are private, and `GAMESNACK_ARTWORK_SCRIPT` is an empty script, so
that nothing reaches the network. `state.test.sh` and `filter.test.sh` cover the
state file and the filters; `artfetch.test.sh` stands its own script in, with
`GAMESNACK_ARTWORK_PERIOD_MS`, `GAMESNACK_ARTWORK_RETRY_MS` and
`GAMESNACK_ARTWORK_PAUSE_MS`. `scan.test.sh` uses an
adapter of its own and `GAMESNACK_SCAN_INTERVAL_MS` and
`GAMESNACK_SCAN_LIMIT_MS`; `launch.test.sh` starts a script which opens a probe
window, with `GAMESNACK_LAUNCH_WAIT_MS`, and has the programs which cannot be
run and the message about them, with `GAMESNACK_NOTICE_MS`; its games run in
units of the real user manager, which it stops by name, and a fake `systemctl` or
`systemd-run` in GameSnack's `PATH` stands for a manager which is missing, fails
or hangs. The pointer is `tests/nested/vpointer.c`
(`zwlr_virtual_pointer_v1`); `tests/shell/probe` is a window that logs what it
gets, and `tests/shell/floor` a background surface that proves click-through.
`hotkeys.test.sh` sets hotkeys on the page and presses them, with
`tests/nested/vkey.c`: a virtual keyboard of the headless sway, as niri reads
the physical keys and `wtype` makes up its own. It writes to the config of the
nested niri only, and refuses any other.
`controller.test.sh` stands a script in for `gamesnack-pad`, which prints what
is written into a fifo, and locks the nested session with `tests/shell/lock`;
`controller-pad.test.sh` builds the real one and hides every device from it.
`lib.sh` points `GAMESNACK_PAD` at nothing, so that no pad which is plugged in
reaches another test.
The settings are covered by `tests/backend/settings.test.sh` (the script) and
`sources.test.sh` (the scan), `tests/shell/settings.test.sh` (every one changed
while running; `GAMESNACK_SETTINGS_SCRIPT` stands in another writer, and the
debug target `gamesnack-settings` has `get`, `rules` and `change`) and
`tests/ui/settings.test.sh` (what is drawn). `tests/ui/ground.test.sh` takes
screenshots on two wallpapers: at `backdrop` 1 no pixel may differ, at rest, in
every shape of window and state; `GAMESNACK_FADE_MS` stretches the fade, so that
it can take pictures in the middle of one. `tests/ui/logo.test.sh` draws
generated logos, dark, light and broken, and compares them on screenshots with
those of a copy of GameSnack which changes none. `tests/ui/cards-small.test.sh`
and `cards-large.test.sh` run the layout checks of `controls.test.sh` at both ends
of `cardSize`, through `GAMESNACK_TEST_SETTINGS`. `tests/ui/sizes.test.sh`
compares the rectangles of the default sizes with recorded numbers, in every
design, and then has each of `cardSize` and `selectedSize` change what it should
and nothing lie over anything else at the ends, and the same of `outline`; `tests/ui/position.test.sh` has
the covers at the top: the order from the top in every design and size of window,
the facts, the search, a message, an empty library, switching while it runs,
clicks, and a bar panel at the top;
`tests/ui/light.test.sh` has the four lights of `modern` (the debug function
`breath`, and `GAMESNACK_LIGHT_SLOW`) and counts the frames of each at rest.
`tests/ui/design.test.sh`
changes, breaks and removes made-up files of DankMaterialShell, and reads the
colours and the contrast of the design `dms` from screenshots. Tests run with the
default design, `dms`. Those which check what the classic one looks like
(`ground`, `logo` and `settings` of `tests/ui/`) say `classic` with `set_design`
of `lib.sh`, as do `cards-small` and `cards-large` through their settings.
`alone-classic.test.sh`, `controls-classic.test.sh` and `page-classic.test.sh`
run `alone`, `controls` and `page` once more with the classic design.
`tests/ui/modern.test.sh` has the design `modern`: the shapes of its row, the
mask while it moves, the colour of the art, when a light runs (the debug target
has `lights`), rest, and the contrast on screenshots; `pointer-modern.test.sh`
and `alone-modern.test.sh` are `pointer.test.sh` and `alone.test.sh` with it,
`controls-modern.test.sh` and `page-modern.test.sh` those of `tests/ui/`.
`GAMESNACK_LIGHT_SLOW` stretches the laps, for pictures. The settings page is
covered
by `tests/shell/page.test.sh` (keys, pointer, pad, the monitor on trial, the
key), `games.test.sh` (own games and pictures, with the real `manual.sh` and
scan; `GAMESNACK_MANUAL_SCRIPT` and `GAMESNACK_MANUAL_LIMIT_MS` stand a slow or
broken one in), `typed.test.sh` (`Typed.js`), `capture.test.sh` (buttons
changed by pressing them; `GAMESNACK_CAPTURE_MS` is how long it waits) and
`tests/ui/page.test.sh` (where everything is, in every shape of window); the pad's side of it also in
`controller.test.sh`.
`GAMESNACK_TEST_OUTPUTS` (`NAME=SCREEN,NAME2=`) adds monitors to choose from,
drawn on the screen named or nowhere, and `GAMESNACK_MONITOR_TRIAL_MS` is the
time a new one is on trial.
The nested niri has one output, so `output.test.sh` and `auto.test.sh` stand a
fake `niri` in GameSnack's `PATH`.

`generic.test.sh` runs GameSnack without an adapter, in a nested niri of which it
is not told. `tests/compositor/choice.test.sh` holds the two rules for the choice
of the adapter against a table of environments, and
`tests/install/compositors.test.sh` judges the unit's conditions with
`systemd-analyze condition`.

`alone.test.sh` leaves GameSnack alone for 60 s and counts CPU time and frames,
with `tests/pad/harness.c` as the pad helper and its virtual pad.
`crash.test.sh` kills it, starts it again against the clock, lets writes fail as
on a full disk and breaks a copy of the configuration. `resume.test.sh` moves its
wall clock while its timers run (`tests/shell/clock.c`, preloaded), sets it back,
and freezes it under a locked screen. `monitor.test.sh` takes real outputs away
and gives them back in a headless sway of its own, with a script for niri, as a
nested niri has one output which cannot go; sway gives a layer surface on the
bottom layer no keyboard, so keys are not part of it.

`hide.test.sh` puts GameSnack away and brings it back, by the arrow, the handle
and the command, and checks what is left meanwhile.

`wtype` gives every call its own keymap, on the same key codes, and niri does
not send a keymap again that is equal to the last one. A surface that has just
got the keyboard then reads a `Right` as `Escape`; `press` in `lib.sh` avoids
that with a spare key.

Only a session with two monitors can confirm:

- the settings page: moving to another monitor and keeping it or going back,
  with the keys and the pointer coming along; typing and pasting the key with the
  user's keyboard layout and clipboard manager;
- a game started by a click on a cover, while the other monitor is the focused
  one, opens on the monitor of GameSnack and gets the keyboard;
- dead keys, compose and the input method in use write into the search field,
  and a click on a category or a button keeps navigation mode, also with
  `focus-follows-mouse`;

- `nav` from the other monitor really moves niri's focus, takes the keys, and
  Escape brings focus and pointer back;
- automatic mode comes on when the focus moves to the empty desktop, by key
  binding and by pointer, goes off when it moves to the other monitor, and never
  comes on or moves anything while you work there;
- the behaviour next to the real DMS bar, its popups and notifications, the DMS
  launcher and the lock screen: that they get the keys and GameSnack gets them
  back;
- that no blink is visible at the monitor's real refresh rate.
