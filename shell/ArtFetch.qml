import QtQuick
import Quickshell
import Quickshell.Io

// Downloads missing art with backend/artwork.sh after scans, if there is a key.
// At most once an hour, unless there are new games or games left over. The
// variables of the environment are for the tests.
Scope {
    id: root

    // There is a key and fetching is not switched off.
    required property bool allowed
    // Counts changes of the settings.
    required property int revision
    // The library.
    required property var games

    readonly property string script: Quickshell.env("GAMESNACK_ARTWORK_SCRIPT")
        || Quickshell.shellDir + "/../backend/artwork.sh"
    readonly property int period: Number(Quickshell.env("GAMESNACK_ARTWORK_PERIOD_MS")) || 3600000
    readonly property int retry: Number(Quickshell.env("GAMESNACK_ARTWORK_RETRY_MS")) || 1800000
    readonly property int pause: Number(Quickshell.env("GAMESNACK_ARTWORK_PAUSE_MS")) || 60000

    // When the last fetch started, and the ids there were then.
    property double last: 0
    property var known: new Set()
    property double before: 0
    property var knownBefore: new Set()
    // SteamGridDB cannot be reached or asked to wait: not before this.
    property double notBefore: 0
    // SteamGridDB rejected the key: not until the settings change.
    property bool rejected: false
    property string complaint: ""
    property int status: -1
    property bool stopped: false
    // The settings the running fetch was started with.
    property int startRevision: 0

    // Something was downloaded: a scan puts it into the library.
    signal downloaded

    // A scan has succeeded. The library may not have been read yet.
    function scanned(): void {
        // Not restarted: scans in quick succession must not hold it off.
        decide.start();
    }

    // A game is shown again and lacks art, which was not asked for while it was
    // hidden: due now rather than in up to an hour.
    function shownAgain(): void {
        last = 0;
        decide.restart();
    }

    // Whether SteamGridDB is still to be left alone. A wait longer than any which
    // is set means that the clock was set back meanwhile.
    function waiting(): bool {
        const left = notBefore - Date.now();
        return left > 0 && left <= retry;
    }

    function due(): void {
        if (!allowed || rejected || process.running || waiting()) return;
        // Less than nothing when the clock was set back.
        const since = Date.now() - last;
        if (since >= 0 && since < period && games.every(game => known.has(game.id))) return;
        start();
    }

    function start(): void {
        if (!allowed || rejected || process.running || waiting()) return;
        more.stop();
        before = last;
        knownBefore = known;
        last = Date.now();
        known = new Set(games.map(game => game.id));
        status = -1;
        stopped = false;
        startRevision = revision;
        process.running = true;
        watchdog.interval = 900000;
        watchdog.restart();
    }

    function stop(): void {
        stopped = true;
        process.running = false;
        watchdog.interval = 5000;
        watchdog.restart();
    }

    function complain(lines: var): void {
        const next = lines.join("\n");
        if (next === complaint) return;
        complaint = next;
        for (const line of lines) console.warn(line);
    }

    function done(): void {
        watchdog.stop();
        const summary = output.text.match(/gamesnack artwork: (\d+) downloaded, (\d+) not found, \d+ failed, (\d+) games left/);
        const got = Number(summary?.[1] ?? 0);
        const missing = Number(summary?.[2] ?? 0);
        const left = Number(summary?.[3] ?? 0);
        const lines = errors.text.split("\n").filter(line => line !== "")
            .map(line => line.startsWith("gamesnack") ? line : "gamesnack artwork: " + line);
        if (got > 0) console.info("gamesnack: artwork: " + got + " downloaded, " + left + " games left");
        if (stopped) {
            // By us: nothing to make of its status.
        } else if (status === 0) {
            complain(lines);
            // Only while it gets somewhere, so that this cannot go on for ever.
            if (left > 0 && got + missing > 0) more.restart();
        } else if (status === 69) {
            last = 0;
            notBefore = Date.now() + retry;
            complain(["gamesnack: artwork: SteamGridDB cannot be reached or asked to wait, trying again later"]);
        } else if (status === 75) {
            // Another fetch is running: as if this one had not been started.
            last = before;
            known = knownBefore;
        } else if (status === 77) {
            // Unless the key has been changed meanwhile.
            rejected = startRevision === revision;
            complain(["gamesnack: artwork: SteamGridDB rejected the key, not trying again until the settings change"]);
        } else {
            complain(["gamesnack: artwork: fetch failed (exit status " + status + "): "
                + (lines[lines.length - 1] ?? "no message")]);
        }
        if (got > 0) downloaded();
    }

    onRevisionChanged: {
        rejected = false;
        last = 0;
        complaint = "";
    }

    onAllowedChanged: {
        if (allowed) return;
        more.stop();
        if (process.running) stop();
    }

    Timer {
        id: decide
        interval: 500
        onTriggered: root.due()
    }

    // Between two fetches when games are left.
    Timer {
        id: more
        interval: root.pause
        onTriggered: root.start()
    }

    // The script gets no arguments but "fetch": it reads the key itself, which
    // must not show in a command line. It ends by its own deadline of 600 s; this
    // is only against one that hangs.
    Process {
        id: process
        // pdeathsig: the child holds the lock of "gamesnack run", so it must not
        // outlive the shell.
        command: ["setpriv", "--pdeathsig", "TERM", "--", "bash", root.script, "fetch"]
        stdout: StdioCollector { id: output }
        stderr: StdioCollector { id: errors }
        onExited: (exitCode, exitStatus) => root.status = exitStatus === 0 ? exitCode : -1
        // Not "exited", which is not sent when the start itself fails.
        onRunningChanged: if (!running) root.done()
    }

    // TERM first, so that it cleans up.
    Timer {
        id: watchdog
        onTriggered: {
            if (root.stopped) {
                process.signal(9);
                return;
            }
            console.warn("gamesnack: artwork: fetch did not finish in 15 minutes, stopped");
            root.stop();
        }
    }
}
