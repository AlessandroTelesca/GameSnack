import QtQuick
import Quickshell
import Quickshell.Io

// What niri's event stream says, as far as GameSnack needs it: where the focus
// is and which outputs show a workspace without windows.
Scope {
    id: root

    // The whole state has arrived and the stream is alive. Everything below is
    // empty otherwise.
    readonly property bool connected: internal.connected
    readonly property string focusedOutput: internal.focusedOutput
    // The window that has the keyboard, null if none has.
    readonly property var focusedWindowId: internal.focusedWindowId

    signal windowOpened(id: var)
    signal windowClosed(id: var)
    // A workspace has another active window now.
    signal windowActivated
    // switched: the output did not show this workspace before.
    signal workspaceFocused(output: string, switched: bool)

    // Whether the workspace shown on that output has no window.
    function isEmpty(output: string): bool {
        return internal.emptyOutputs.includes(output);
    }

    QtObject {
        id: internal

        property bool connected: false
        property string focusedOutput: ""
        property var focusedWindowId: null
        property var emptyOutputs: []

        // Changed in place, so nothing notices; update() publishes the result.
        // id -> { id, output, active, focused }, and window id -> workspace id.
        property var workspaces: null
        property var windows: null

        property bool outage: false
        property int failures: 0

        function focus(id: var): void {
            if (focusedWindowId !== id) focusedWindowId = id;
        }

        function update(): void {
            if (!workspaces || !windows) return;
            const occupied = new Set(windows.values());
            const empty = [];
            let output = "";
            for (const workspace of workspaces.values()) {
                if (workspace.focused) output = workspace.output;
                if (workspace.active && !occupied.has(workspace.id)) empty.push(workspace.output);
            }
            empty.sort();
            if (empty.join("\n") !== emptyOutputs.join("\n")) emptyOutputs = empty;
            focusedOutput = output;
            if (connected) return;
            connected = true;
            failures = 0;
            if (outage) console.info("gamesnack: niri's event stream is back");
            outage = false;
        }

        // Unknown events are ignored.
        function read(line: string): void {
            let event;
            try {
                event = JSON.parse(line);
            } catch (error) {
                return;
            }
            if (event.WorkspacesChanged) {
                workspaces = new Map(event.WorkspacesChanged.workspaces.map(w =>
                    [w.id, { id: w.id, output: w.output ?? "", active: w.is_active, focused: w.is_focused }]));
                update();
            } else if (event.WindowsChanged) {
                const all = event.WindowsChanged.windows;
                windows = new Map(all.map(w => [w.id, w.workspace_id]));
                focus(all.find(w => w.is_focused)?.id ?? null);
                update();
            } else if (!workspaces || !windows) {
                return;
            } else if (event.WindowOpenedOrChanged) {
                const window = event.WindowOpenedOrChanged.window;
                const opened = !windows.has(window.id);
                if (window.is_focused) focus(window.id);
                else if (focusedWindowId === window.id) focus(null);
                // Also sent for every change of a title.
                if (windows.get(window.id) === window.workspace_id) return;
                windows.set(window.id, window.workspace_id);
                update();
                if (opened) root.windowOpened(window.id);
            } else if (event.WindowClosed) {
                const id = event.WindowClosed.id;
                windows.delete(id);
                if (focusedWindowId === id) focus(null);
                update();
                root.windowClosed(id);
            } else if (event.WindowFocusChanged) {
                focus(event.WindowFocusChanged.id ?? null);
            } else if (event.WorkspaceActiveWindowChanged) {
                root.windowActivated();
            } else if (event.WorkspaceActivated) {
                const { id, focused } = event.WorkspaceActivated;
                const workspace = workspaces.get(id);
                if (!workspace) return;
                const switched = !workspace.active;
                for (const other of workspaces.values()) {
                    if (other.output === workspace.output) other.active = other === workspace;
                    if (focused) other.focused = other === workspace;
                }
                update();
                if (focused) root.workspaceFocused(workspace.output, switched);
            }
        }

        function lost(): void {
            connected = false;
            focusedOutput = "";
            focusedWindowId = null;
            emptyOutputs = [];
            workspaces = null;
            windows = null;
            if (!outage) console.warn("gamesnack: no event stream from niri, retrying");
            outage = true;
            retry.interval = [1000, 2000, 5000, 30000][Math.min(failures, 3)];
            failures++;
            retry.start();
        }
    }

    Process {
        id: stream
        running: true
        // pdeathsig: the child holds the lock of "gamesnack run", so it must not
        // outlive the shell.
        command: ["setpriv", "--pdeathsig", "TERM", "--", "niri", "msg", "--json", "event-stream"]
        stdout: SplitParser {
            onRead: line => internal.read(line)
        }
        // Not "exited", which is not sent when the start itself fails.
        onRunningChanged: if (!running) internal.lost()
    }

    Timer {
        id: retry
        onTriggered: stream.running = true
    }
}
