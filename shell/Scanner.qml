import QtQuick
import Quickshell
import Quickshell.Io

// Runs backend/scan.sh, which writes library.json: at start, after windows have
// closed (a game may be an install or an update), and every 5 minutes. Never
// twice at once. The variables of the environment are for the tests.
Scope {
    id: root

    readonly property bool enabled: Quickshell.env("GAMESNACK_NO_SCAN") !== "1"
    readonly property int period: Number(Quickshell.env("GAMESNACK_SCAN_INTERVAL_MS")) || 300000
    // How long a scan may take.
    readonly property int limit: Number(Quickshell.env("GAMESNACK_SCAN_LIMIT_MS")) || 60000
    readonly property string script: Quickshell.shellDir + "/../backend/scan.sh"

    // A trigger arrived during a scan.
    property bool again: false
    // Of the running scan.
    property bool busy: false
    property bool hung: false
    property int status: -1
    // When the last scan for a closed window started.
    property double closeScan: 0
    // What was complained about last: the same is not logged twice in a row.
    property string complaint: ""

    // The library file has been replaced.
    signal written
    // A scan has succeeded, whether it changed anything or not.
    signal scanned

    function scan(): void {
        if (!enabled) return;
        if (busy) {
            again = true;
            return;
        }
        busy = true;
        hung = false;
        status = -1;
        process.running = true;
        watchdog.interval = limit;
        watchdog.restart();
    }

    // Several windows often close at once: one scan, 2 s after the last of them,
    // and for windows not more often than every 10 s. (At most, should the clock
    // have been set back since the last one.)
    function windowClosed(): void {
        if (!enabled) return;
        closed.interval = Math.max(2000, Math.min(10000, closeScan + 10000 - Date.now()));
        closed.restart();
    }

    function done(): void {
        watchdog.stop();
        busy = false;
        report();
        if (!again) return;
        again = false;
        Qt.callLater(scan);
    }

    function report(): void {
        // 75: another scan, one of "gamesnack refresh", is writing the library.
        if (status === 75 && !hung) return;
        const lines = errors.text.split("\n").filter(line => line !== "")
            .map(line => line.startsWith("gamesnack") ? line : "gamesnack scan: " + line);
        let problems = lines;
        if (hung) problems = ["gamesnack: scan did not finish in " + limit / 1000 + " s, stopped"];
        else if (status !== 0)
            problems = ["gamesnack: scan failed (exit status " + status + "): " + (lines[lines.length - 1] ?? "no message")];
        const next = problems.join("\n");
        if (next !== complaint) {
            complaint = next;
            for (const line of problems) console.warn(line);
        }
        const summary = output.text.trim();
        if (status === 0 && summary.endsWith(", changed")) {
            console.info(summary);
            written();
        }
        if (status === 0 && !hung) scanned();
    }

    Component.onCompleted: scan()

    Process {
        id: process
        // pdeathsig: the child holds the lock of "gamesnack run", so it must not
        // outlive the shell.
        command: ["setpriv", "--pdeathsig", "TERM", "--", "bash", root.script]
        stdout: StdioCollector { id: output }
        stderr: StdioCollector { id: errors }
        onExited: (exitCode, exitStatus) => root.status = exitStatus === 0 ? exitCode : -1
        // Not "exited", which is not sent when the start itself fails.
        onRunningChanged: if (!running) root.done()
    }

    // First asks the scan to end, which stops its adapters, then ends it.
    Timer {
        id: watchdog
        onTriggered: {
            if (root.hung) {
                process.signal(9);
                return;
            }
            root.hung = true;
            process.running = false;
            interval = 5000;
            restart();
        }
    }

    Timer {
        id: closed
        onTriggered: {
            root.closeScan = Date.now();
            root.scan();
        }
    }

    Timer {
        interval: root.period
        running: root.enabled
        repeat: true
        onTriggered: root.scan()
    }
}
