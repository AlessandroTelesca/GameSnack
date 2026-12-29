import QtQuick
import Quickshell
import Quickshell.Io

// The global hotkeys, by way of backend/hotkeys.sh, which writes them for the
// compositor. One run at a time, in the order asked for. It outlives the
// settings page, so that a change started there ends.
Scope {
    id: root

    // The variables of the environment are for the tests.
    readonly property string script: Quickshell.env("GAMESNACK_HOTKEYS_SCRIPT")
        || Quickshell.shellDir + "/../backend/hotkeys.sh"

    // The last account of what is set, as "status" gives it, or null.
    property var info: null
    // Why there is none, "" if there is one.
    property string problem: ""
    // The runs to come, each {token, command, input}, and the running one.
    property var queue: []
    property var job: null
    property int tokens: 0
    property int status: -1
    // A change is under way.
    readonly property bool busy: (job !== null && job.command !== "status")
        || queue.some(next => next.command !== "status")

    // Of a run which run() has accepted: its reply, {ok: false, error} included.
    signal finished(int token, var reply)

    function refresh(): void {
        if (!queue.some(next => next.command === "status")) run("status", null);
    }

    function run(command: string, input: var): int {
        const next = { token: ++tokens, command: command, input: input };
        queue = queue.concat([next]);
        Qt.callLater(step);
        return next.token;
    }

    function step(): void {
        if (job !== null || queue.length === 0) return;
        job = queue[0];
        queue = queue.slice(1);
        status = -1;
        runner.command = ["setpriv", "--pdeathsig", "TERM", "--", "bash", script, "--json", job.command];
        runner.stdinEnabled = true;
        runner.running = true;
        watchdog.restart();
    }

    function ended(): void {
        watchdog.stop();
        const run = job;
        let reply = null;
        try {
            reply = JSON.parse(output.text);
        } catch (error) {}
        if (reply?.ok !== true && !reply?.error?.message)
            reply = { ok: false, error: { message: "The program for the hotkeys failed (exit status " + status + ")." } };
        // "check" answers about one combination, the others about all.
        if (reply.ok && reply.binds !== undefined) {
            info = reply;
            problem = "";
        } else if (run.command === "status") {
            info = null;
            problem = reply.error.message;
        }
        job = null;
        finished(run.token, reply);
        // Not from within the handler of the run which has just ended.
        Qt.callLater(step);
    }

    Process {
        id: runner
        stdout: StdioCollector { id: output }
        stderr: StdioCollector {}
        onStarted: {
            if (root.job.input !== null) write(JSON.stringify(root.job.input));
            stdinEnabled = false;
        }
        onExited: (exitCode, exitStatus) => root.status = exitStatus === 0 ? exitCode : -1
        // Not "exited", which is not sent when the start itself fails.
        onRunningChanged: if (!running) root.ended()
    }

    // hotkeys.sh waits 10 s for its lock.
    Timer {
        id: watchdog
        interval: 20000
        onTriggered: runner.signal(9)
    }
}
