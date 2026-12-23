import QtQuick
import Quickshell
import Quickshell.Io

// Some niri actions, "focus-window" among them, make another window active and
// leave the keyboard on a layer surface. Its event stream still shows that
// another window or workspace became active. Runs only while told to.
Scope {
    id: root

    property bool active: false
    signal windowActivated

    Process {
        id: watch
        running: root.active
        // Whether this run of the stream has said anything yet.
        property bool connected: false
        onStarted: connected = false
        // pdeathsig: the child holds the lock of "gamesnack run", so it must not
        // outlive the shell.
        command: ["setpriv", "--pdeathsig", "TERM", "--", "niri", "msg", "--json", "event-stream"]
        stdout: SplitParser {
            onRead: line => {
                let event;
                try {
                    event = JSON.parse(line);
                } catch (error) {
                    return;
                }
                if (!watch.connected) console.info("gamesnack: nav watches the windows");
                watch.connected = true;
                if (event.WorkspaceActiveWindowChanged || event.WorkspaceActivated?.focused)
                    root.windowActivated();
            }
        }
    }
}
