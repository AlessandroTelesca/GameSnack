import QtQuick
import Quickshell
import Quickshell.Wayland

// What GameSnack needs of a compositor. This alone knows nothing: every adapter
// is one of these and sets or replaces what its compositor can do.
//
// A new adapter is such a file in this directory, a line in Compositor.qml and
// its name in Choice.js, which backend/lib/compositor.sh follows. It has to
// provide, as far as its compositor can:
//   - connected, focusedOutput, focusedWindowId, isEmpty() and the four
//     signals, kept up to date from the compositor's own events for as long as
//     GameSnack runs, with all of it empty while they are lost. A process of its
//     own is started with setpriv --pdeathsig, as it holds the lock of
//     "gamesnack run"; outages are logged once.
//   - the three functions for the focused output, with "tool".
//   - automaticSupported, and then autoFocus and what keeps automatic mode's
//     key surface usable.
// Hotkeys are apart from this: backend/hotkeys.sh.
Scope {
    // The state below is known and current. While false it is all empty, and
    // there is no automatic mode and no gamepad.
    property bool connected: false
    // The output which has the focus, "" if unknown.
    property string focusedOutput: ""
    // The window which has the keyboard, null if none has or it is unknown. A
    // surface of the shell layers which has the keys counts as none.
    property var focusedWindowId: null
    // Set by the shell: the key surface of GameSnack has the keyboard. For a
    // compositor which then still names a window as focused.
    property bool keysHeld: false

    // Navigation mode can turn itself on on an empty desktop.
    property bool automaticSupported: false
    // What the key surface of automatic mode asks for, a
    // WlrKeyboardFocus.KeyboardFocus. A session asked for is always on-demand.
    property int autoFocus: WlrKeyboardFocus.OnDemand

    signal windowOpened(id: var)
    signal windowClosed(id: var)
    // A workspace has another active window now.
    signal windowActivated
    // switched: the output did not show this workspace before.
    signal workspaceFocused(output: string, switched: bool)

    // Whether the workspace shown on that output has no window. False if unknown.
    function isEmpty(output: string): bool {
        return false;
    }

    // Making an output the focused one, for OutputFocus.qml: the commands (a
    // program and its arguments, short-lived) and the answer of the first. An
    // empty command: this cannot be done, so nothing is run.
    // The name of the program asked, for the log.
    property string tool: ""

    function focusedOutputCommand(): var {
        return [];
    }

    // The name of the output, "" or an exception if the answer says none.
    function parseFocusedOutput(text: string): string {
        return "";
    }

    function focusOutputCommand(output: string): var {
        return [];
    }
}
