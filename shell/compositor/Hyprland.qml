import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// Hyprland. Its event socket says that something changed, and "hyprctl" is then
// asked what is: the events alone do not tell which workspaces have windows.
//
// Hyprland gives a newly mapped surface the keyboard, over a window too. Another
// surface takes it from there, on-demand or exclusive, and it does not come back
// when that one goes: so keysComeBack is false (see KeyReturn.qml), and
// automatic mode's key surface is on-demand, as exclusive would get nothing by
// it. A window which opens meanwhile gets no keys until that surface is gone.
//
// A surface which has the keys may leave Hyprland naming a window as active:
// hence keysHeld.
Adapter {
    id: root

    connected: internal.connected
    focusedOutput: internal.focusedOutput
    focusedWindowId: internal.held ? null : internal.activeWindow
    automaticSupported: true
    autoFocus: WlrKeyboardFocus.OnDemand
    keysComeBack: false
    tool: "hyprctl"

    // Later: what ends navigation mode takes the key surface away while it is
    // still working out what this one says.
    onKeysHeldChanged: Qt.callLater(() => internal.held = root.keysHeld)

    function isEmpty(output: string): bool {
        return internal.emptyOutputs.includes(output);
    }

    function focusedOutputCommand(): var {
        return ["hyprctl", "-j", "monitors"];
    }

    function parseFocusedOutput(text: string): string {
        return JSON.parse(text).find(monitor => monitor.focused)?.name ?? "";
    }

    // Hyprland with a Lua config takes Lua to dispatch, an older one words; each
    // refuses the other's. Neither says so by its exit code alone, hence "ok".
    // The name goes into a Lua string with all but the plainest of it escaped,
    // and to the shell as an argument of its own.
    function focusOutputCommand(output: string): var {
        const quoted = output.replace(/[\x00-\x2c\x2f\x3a-\x40\x5b-\x5e\x60\x7b-\x7f]/g,
            c => "\\" + String(c.charCodeAt(0)).padStart(3, "0"));
        return ["sh", "-c", 'hyprctl dispatch "$1" | grep -qx ok || hyprctl dispatch focusmonitor "$2" | grep -qx ok',
            "sh", "hl.dsp.focus({ monitor = \"" + quoted + "\" })", output];
    }

    function layersCommand(): var {
        return ["hyprctl", "-j", "layers"];
    }

    // Those above GameSnack (levels 2 and 3, top and overlay), one entry per
    // surface.
    function parseLayers(text: string): var {
        const list = [];
        for (const [monitor, data] of Object.entries(JSON.parse(text)))
            for (const level of ["2", "3"])
                for (const layer of data.levels[level] ?? [])
                    list.push(monitor + " " + level + " " + layer.namespace);
        return list;
    }

    QtObject {
        id: internal

        property bool connected: false
        property string focusedOutput: ""
        property var activeWindow: null
        property var emptyOutputs: []
        // keysHeld, a moment later.
        property bool held: false

        // What was last answered, null before that: the focused monitor's name,
        // what each shows, and the windows.
        property var last: null
        // The state changed while it was being asked.
        property bool again: false
        property bool outage: false
        property int failures: 0

        // Of a workspace: newer versions name it by "address", older ones by
        // "id". "" for none.
        function key(workspace: var): string {
            const name = String(workspace?.address ?? workspace?.id ?? "");
            return name === "0" ? "" : name;
        }

        // The events after which the answer differs. Those of layers change
        // nothing in it.
        function event(line: string): void {
            const name = line.slice(0, line.indexOf(">>"));
            if (name === "openlayer" || name === "closelayer" || name === "configreloaded")
                root.focusMayHaveMoved();
            else if (/^(openwindow|closewindow|movewindow|activewindowv2|workspace|focusedmon|activespecial|moveworkspace|monitoradded|monitorremoved|changefloatingmode|fullscreen|pin)$/.test(name))
                ask();
        }

        function ask(): void {
            if (query.running) {
                again = true;
                return;
            }
            query.running = true;
            watchdog.restart();
        }

        function answered(ok: bool, text: string): void {
            watchdog.stop();
            if (!socket.connected) return;
            let next;
            try {
                if (ok) next = read(JSON.parse(text));
            } catch (error) {}
            if (!next) {
                lost();
                return;
            }
            const before = last;
            last = next;
            update(next);
            if (before) announce(before, next);
            root.focusMayHaveMoved();
            if (!again) return;
            again = false;
            ask();
        }

        function read(answer: var): var {
            const [monitors, clients, active] = answer;
            const windows = new Map(clients.filter(c => c.mapped !== false)
                .map(c => [c.address, { workspace: key(c.workspace), hidden: c.hidden === true }]));
            return {
                monitors: monitors.map(m => ({
                    name: String(m.name),
                    focused: m.focused === true,
                    workspace: key(m.activeWorkspace),
                    special: key(m.specialWorkspace)
                })),
                windows: windows,
                window: active.address ?? null
            };
        }

        function update(state: var): void {
            const occupied = new Set();
            for (const window of state.windows.values())
                if (!window.hidden) occupied.add(window.workspace);
            const empty = state.monitors.filter(m => !occupied.has(m.workspace) && !occupied.has(m.special))
                .map(m => m.name).sort();
            if (empty.join("\n") !== emptyOutputs.join("\n")) emptyOutputs = empty;
            focusedOutput = state.monitors.find(m => m.focused)?.name ?? "";
            if (activeWindow !== state.window) activeWindow = state.window;
            if (connected) return;
            connected = true;
            failures = 0;
            if (outage) console.info("gamesnack: Hyprland's event socket is back");
            outage = false;
        }

        function announce(before: var, after: var): void {
            for (const id of before.windows.keys())
                if (!after.windows.has(id)) root.windowClosed(id);
            const was = before.monitors.find(m => m.focused), is = after.monitors.find(m => m.focused);
            let activated = was?.name === is?.name && before.window !== null && after.window !== null
                && before.window !== after.window;
            for (const [id, window] of after.windows) {
                if (before.windows.has(id)) continue;
                root.windowOpened(id);
                // It gets no keys from a layer surface which has them.
                if (window.workspace === is?.workspace || window.workspace === is?.special) activated = true;
            }
            if (activated) root.windowActivated();
            if (!is) return;
            const old = before.monitors.find(m => m.name === is.name);
            const switched = old !== undefined && (old.workspace !== is.workspace || old.special !== is.special);
            if (was?.name !== is.name || switched) root.workspaceFocused(is.name, switched);
        }

        function lost(): void {
            connected = false;
            focusedOutput = "";
            activeWindow = null;
            emptyOutputs = [];
            last = null;
            again = false;
            if (!outage) console.warn("gamesnack: no event socket or answer from Hyprland, retrying");
            outage = true;
            retry.interval = [1000, 2000, 5000, 30000][Math.min(failures, 3)];
            failures++;
            retry.restart();
        }
    }

    Socket {
        id: socket
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/hypr/" + Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
            + "/.socket2.sock"
        parser: SplitParser {
            onRead: line => internal.event(line)
        }
        onConnectedChanged: {
            if (connected) internal.ask();
            else if (!retry.running) internal.lost();
        }
        // Also when it cannot connect at all, which changes nothing above.
        onError: if (!retry.running) internal.lost()
        Component.onCompleted: connected = true
    }

    // The socket is left alone while it is there: an answer may fail by itself.
    Timer {
        id: retry
        onTriggered: {
            if (socket.connected) internal.ask();
            else socket.connected = true;
        }
    }

    // Short-lived, as it holds the lock of "gamesnack run".
    Process {
        id: query
        command: ["env", "sh", "-c", "printf '[' && hyprctl -j monitors && printf ',' && hyprctl -j clients"
            + " && printf ',' && hyprctl -j activewindow && printf ']'"]
        stdout: StdioCollector { id: reply }
        onExited: (exitCode, exitStatus) => internal.answered(exitCode === 0 && exitStatus === 0, reply.text)
    }

    Timer {
        id: watchdog
        interval: 1000
        onTriggered: {
            if (query.running) query.running = false;
            else internal.answered(false, "");
        }
    }
}
