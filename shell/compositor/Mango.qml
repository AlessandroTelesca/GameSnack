import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Mango (mangowm), by "mmsg watch all-monitors" and "mmsg watch all-clients",
// each of which says all of it on every change of the focus or the layout.
//
// Mango gives an on-demand surface the keyboard when it is mapped, unless an
// exclusive one or a lock screen has it, and takes it away again for a window,
// another surface, and on a switch to a tag without a window. Exclusive focus on
// the bottom layer would be over windows, and launchers above it would get no
// keys: so the key surface of automatic mode is on-demand, and the keys do not
// come back by themselves (keysComeBack, see KeyReturn.qml).
//
// A surface of the shell layers which has the keys leaves Mango naming the
// window as focused: hence keysHeld.
Adapter {
    id: root

    connected: internal.connected
    focusedOutput: internal.focusedOutput
    focusedWindowId: internal.held ? null : internal.activeWindow
    automaticSupported: true
    autoFocus: WlrKeyboardFocus.OnDemand
    keysComeBack: false
    tool: "mmsg"

    // Later: what ends navigation mode takes the key surface away while it is
    // still working out what this one says.
    onKeysHeldChanged: Qt.callLater(() => internal.held = root.keysHeld)

    function isEmpty(output: string): bool {
        return internal.emptyOutputs.includes(output);
    }

    function focusedOutputCommand(): var {
        return ["mmsg", "get", "all-monitors"];
    }

    function parseFocusedOutput(text: string): string {
        return JSON.parse(text).monitors.find(monitor => monitor.active)?.name ?? "";
    }

    // Mango takes a name for a regular expression, which may match anywhere in
    // one: "DP-1" would do for "eDP-1".
    function focusOutputCommand(output: string): var {
        return ["mmsg", "dispatch", "focusmon,^" + output.replace(/[^A-Za-z0-9_]/g, "\\$&") + "$"];
    }

    function layersCommand(): var {
        return ["mmsg", "get", "all-layers"];
    }

    // Those above GameSnack, one entry per surface.
    function parseLayers(text: string): var {
        return JSON.parse(text).layers.filter(layer => layer.layer === "top" || layer.layer === "overlay")
            .map(layer => layer.monitor + " " + layer.layer + " " + layer.name);
    }

    QtObject {
        id: internal

        property bool connected: false
        property string focusedOutput: ""
        property var activeWindow: null
        property var emptyOutputs: []
        // keysHeld, a moment later.
        property bool held: false

        // What the streams last said, null while unknown:
        // [{ name, active, overview, tags, window }] and id -> { output, visible }.
        property var monitors: null
        property var clients: null

        property bool outage: false

        function update(): void {
            if (!monitors || !clients) return;
            const occupied = new Set();
            for (const client of clients.values())
                if (client.visible) occupied.add(client.output);
            const empty = monitors.filter(m => !m.overview && !occupied.has(m.name)).map(m => m.name).sort();
            if (empty.join("\n") !== emptyOutputs.join("\n")) emptyOutputs = empty;
            const current = monitors.find(m => m.active);
            focusedOutput = current?.name ?? "";
            const window = current?.window ?? null;
            if (activeWindow !== window) activeWindow = window;
            if (connected) return;
            connected = true;
            if (outage) console.info("gamesnack: Mango's event stream is back");
            outage = false;
        }

        // False for a line which is not one of the stream's.
        function readMonitors(line: string): bool {
            let list;
            try {
                list = JSON.parse(line).monitors.map(m => ({
                    name: String(m.name),
                    active: m.active === true,
                    // Tag 0 is the overview, which covers the desktop.
                    overview: m.active_tags.includes(0),
                    tags: m.active_tags.join(" "),
                    window: m.active_client?.id ?? null
                }));
            } catch (error) {
                return false;
            }
            const before = monitors;
            monitors = list;
            update();
            if (before && clients) announce(before, list);
            root.focusMayHaveMoved();
            return true;
        }

        function announce(before: var, after: var): void {
            const was = before.find(m => m.active), is = after.find(m => m.active);
            let activated = false;
            for (const monitor of after) {
                const old = before.find(m => m.name === monitor.name);
                if (old && old.window !== null && monitor.window !== null && old.window !== monitor.window)
                    activated = true;
            }
            if (activated) root.windowActivated();
            if (!is) return;
            const old = before.find(m => m.name === is.name);
            const switched = old !== undefined && old.tags !== is.tags;
            if (was?.name !== is.name || switched) root.workspaceFocused(is.name, switched);
        }

        function readClients(line: string): bool {
            let next;
            try {
                next = new Map(JSON.parse(line).clients.map(c =>
                    [c.id, { output: String(c.monitor), visible: c.is_visible === true }]));
            } catch (error) {
                return false;
            }
            const before = clients;
            clients = next;
            update();
            if (!before) return true;
            for (const id of before.keys())
                if (!next.has(id)) root.windowClosed(id);
            for (const id of next.keys())
                if (!before.has(id)) root.windowOpened(id);
            return true;
        }

        function lost(): void {
            connected = false;
            focusedOutput = "";
            activeWindow = null;
            emptyOutputs = [];
            if (!outage) console.warn("gamesnack: no event stream from Mango, retrying");
            outage = true;
        }
    }

    // One "mmsg watch", started again when it ends.
    component Stream: Scope {
        id: stream

        required property string what
        required property var read
        signal ended

        property int failures: 0

        Process {
            id: child
            running: true
            // pdeathsig: the child holds the lock of "gamesnack run", so it must
            // not outlive the shell.
            command: ["setpriv", "--pdeathsig", "TERM", "--", "mmsg", "watch", stream.what]
            stdout: SplitParser {
                onRead: line => {
                    if (stream.read(line)) stream.failures = 0;
                }
            }
            // Not "exited", which is not sent when the start itself fails.
            onRunningChanged: {
                if (running) return;
                stream.ended();
                retry.interval = [1000, 2000, 5000, 30000][Math.min(stream.failures, 3)];
                stream.failures++;
                retry.start();
            }
        }

        Timer {
            id: retry
            onTriggered: child.running = true
        }
    }

    Stream {
        what: "all-monitors"
        read: line => internal.readMonitors(line)
        onEnded: {
            internal.monitors = null;
            internal.lost();
        }
    }

    Stream {
        what: "all-clients"
        read: line => internal.readClients(line)
        onEnded: {
            internal.clients = null;
            internal.lost();
        }
    }
}
