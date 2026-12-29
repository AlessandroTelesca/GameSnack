import QtQuick
import Quickshell
import Quickshell.Io
import "compositor"

// The keyboard may only be had on the focused output (so on niri), so navigation
// mode makes the configured one focused first and goes back afterwards. Calls to
// the compositor run one at a time; next() decides what is still needed after
// each. Where the adapter has no command for it, the keys are just taken.
Scope {
    id: root

    required property Adapter compositor
    // Time to take the keyboard: the wanted output is active, or the compositor
    // could not tell and we try anyway.
    property bool ready: false

    // Output to make active, empty outside navigation mode.
    property string wanted: ""
    // Output we moved away from, empty if we did not.
    property string previous: ""
    property bool goBack: false
    // The call that is running: "query", "move", "return" or none.
    property string step: ""

    function acquire(output: string): void {
        wanted = output;
        ready = false;
        goBack = false;
        next();
    }

    function release(back: bool): void {
        wanted = "";
        ready = false;
        goBack = back;
        if (!back) previous = "";
        next();
    }

    function next(): void {
        if (step !== "") return;
        if (wanted !== "") {
            if (ready) return;
            const query = compositor.focusedOutputCommand();
            if (query.length === 0) ready = true;
            else run("query", query);
        } else if (goBack && previous !== "") {
            const name = previous;
            previous = "";
            run("return", compositor.focusOutputCommand(name));
        }
    }

    function run(name: string, command: var): void {
        step = name;
        // Through env, so that a missing program is just another failed command.
        call.command = ["env", ...command];
        call.running = true;
        watchdog.restart();
    }

    function complain(what: string): void {
        console.warn("gamesnack: nav: " + compositor.tool + " could not " + what + ", carrying on");
    }

    function done(ok: bool): void {
        const finished = step;
        step = "";
        watchdog.stop();
        if (finished === "query") queried(ok, reply.text);
        else if (finished === "move") moved(ok);
        else if (!ok) complain("return to the previous output");
        next();
    }

    function queried(ok: bool, text: string): void {
        if (wanted === "") return;
        let name = "";
        try {
            name = compositor.parseFocusedOutput(text);
        } catch (error) {}
        if (!ok || name === "") {
            complain("tell the focused output");
            ready = true;
        } else if (name === wanted) {
            ready = true;
        } else {
            previous = name;
            run("move", compositor.focusOutputCommand(wanted));
        }
    }

    function moved(ok: bool): void {
        if (!ok) {
            previous = "";
            complain("focus the configured output");
        }
        if (wanted !== "") ready = true;
    }

    // Must stay short-lived: children inherit the lock that "gamesnack run" holds.
    Process {
        id: call
        stdout: StdioCollector { id: reply }
        onExited: (exitCode, exitStatus) => root.done(exitCode === 0 && exitStatus === 0)
    }

    Timer {
        id: watchdog
        interval: 1000
        onTriggered: {
            if (call.running) call.running = false;
            else root.done(false);
        }
    }
}
