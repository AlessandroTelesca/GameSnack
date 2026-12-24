import QtQuick
import Quickshell
import Quickshell.Io

// Starts games through niri, so that they are children of niri: as children of
// GameSnack they would end with it.
Scope {
    id: root

    // The game on its way: from the activation until a window opens, the start
    // fails or "wait" has passed. "" if none.
    property string launchingId: ""

    // niri has taken the command.
    signal accepted(id: string)

    // How long a start counts as on its way. The variable is for the tests.
    readonly property int wait: Number(Quickshell.env("GAMESNACK_LAUNCH_WAIT_MS")) || 15000
    // id -> when it was started. These are not started a second time yet.
    property var starts: new Map()

    // Ids come from a file and go into log lines.
    function printable(id: string): string {
        return id.replace(/[\x00-\x1f\x7f]/g, " ");
    }

    // False if the entry has no command: then nothing at all happens. The
    // arguments are untrusted: they go to niri as they are, never through a shell.
    function launch(game: var): bool {
        if (game.launch.length === 0 || game.launch[0] === "") {
            console.warn("gamesnack: cannot launch " + printable(game.id) + ": no command in the library");
            return false;
        }
        const now = Date.now();
        // Less than nothing when the clock was set back.
        const since = now - starts.get(game.id);
        if (starts.has(game.id) && since >= 0 && since < wait) {
            console.info("gamesnack: already starting " + printable(game.id));
            return true;
        }
        starts.set(game.id, now);
        launchingId = game.id;
        expiry.restart();
        const call = spawn.createObject(root, {
            gameId: game.id,
            // Through env, so that a missing niri is just another failed command.
            command: ["env", "niri", "msg", "action", "spawn", "--", ...game.launch]
        });
        call.running = true;
        return true;
    }

    // Any new window counts: the one of a game cannot be told apart.
    function windowOpened(): void {
        starts.clear();
        expiry.stop();
        launchingId = "";
    }

    function finished(id: string, problem: string): void {
        if (problem === "") {
            console.info("gamesnack: launch " + printable(id));
            accepted(id);
            return;
        }
        console.warn("gamesnack: cannot launch " + printable(id) + ": " + problem);
        starts.delete(id);
        if (launchingId !== id) return;
        expiry.stop();
        launchingId = "";
    }

    Timer {
        id: expiry
        interval: root.wait
        onTriggered: root.launchingId = ""
    }

    // One per start, so that a niri that hangs does not hold up the next one.
    // Must stay short-lived: children inherit the lock that "gamesnack run" holds.
    Component {
        id: spawn

        Process {
            id: call

            required property string gameId
            property int status: -1
            property bool hung: false
            property Timer watchdog: Timer {
                interval: 3000
                running: call.running
                onTriggered: {
                    call.hung = true;
                    call.signal(9);
                }
            }

            stderr: StdioCollector { id: errors }
            onExited: (exitCode, exitStatus) => status = exitStatus === 0 ? exitCode : -1
            // Not "exited", which is not sent when the start itself fails.
            onRunningChanged: {
                if (running) return;
                let problem = "";
                if (hung) problem = "niri did not answer";
                else if (status === 127) problem = "niri not found";
                else if (status !== 0) problem = "niri msg failed: " + (errors.text.trim().split("\n")[0] || "no message");
                root.finished(gameId, problem);
                destroy();
            }
        }
    }
}
