import QtQuick
import Quickshell
import Quickshell.Io

// niri only gives the keyboard to surfaces on the active output, so navigation
// mode makes the configured one active first and goes back afterwards. Calls to
// niri run one at a time; next() decides what is still needed after each.
Scope {
    id: root

    // Time to take the keyboard: the wanted output is active, or niri could not
    // tell and we try anyway.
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
            if (!ready) run("query", ["--json", "focused-output"]);
        } else if (goBack && previous !== "") {
            const name = previous;
            previous = "";
            run("return", ["action", "focus-monitor", name]);
        }
    }

    function run(name: string, args: var): void {
        step = name;
        // Through env, so that a missing niri is just another failed command.
        niri.command = ["env", "niri", "msg", ...args];
        niri.running = true;
        watchdog.restart();
    }

    function complain(what: string): void {
        console.warn("gamesnack: nav: niri msg could not " + what + ", carrying on");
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
            name = JSON.parse(text)?.name ?? "";
        } catch (error) {}
        if (!ok || name === "") {
            complain("tell the focused output");
            ready = true;
        } else if (name === wanted) {
            ready = true;
        } else {
            previous = name;
            run("move", ["action", "focus-monitor", wanted]);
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
        id: niri
        stdout: StdioCollector { id: reply }
        onExited: (exitCode, exitStatus) => root.done(exitCode === 0 && exitStatus === 0)
    }

    Timer {
        id: watchdog
        interval: 1000
        onTriggered: {
            if (niri.running) niri.running = false;
            else root.done(false);
        }
    }
}
