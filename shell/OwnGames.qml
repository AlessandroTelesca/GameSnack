import QtQuick
import Quickshell
import Quickshell.Io

// The user's own games and the pictures set by hand, by way of backend/manual.sh,
// the only writer of games.json. One run at a time. It outlives the settings
// page, so that a change started there ends, and unsaved forms are kept.
Scope {
    id: root

    // The variables of the environment are for the tests.
    readonly property string script: Quickshell.env("GAMESNACK_MANUAL_SCRIPT")
        || Quickshell.shellDir + "/../backend/manual.sh"
    // manual.sh waits 10 s for its lock.
    readonly property int limit: Number(Quickshell.env("GAMESNACK_MANUAL_LIMIT_MS")) || 30000

    // [{id, title, command, cover, hero, logo}]
    property var games: []
    // The pictures set by hand for other games: {ID: {cover, hero, logo}}.
    property var art: ({})
    property bool loaded: false
    // Why they cannot be read, "" if they can.
    property string problem: ""

    // The running job, the change which waits for a list to be read, and whether
    // the list is to be read after them.
    property var job: null
    property var queued: null
    property bool stale: false
    // A change is under way.
    readonly property bool busy: queued !== null || (job !== null && !job.list)
    // What was typed into forms and not saved: {FORM: {FIELD: text}}. Only what
    // differs from what is saved.
    property var drafts: ({})

    property int tokens: 0
    property int status: -1
    property bool hung: false

    // Of a job which run() has accepted: its token, and the reply of the last
    // step.
    signal finished(int token, var reply)
    signal failed(int token, int status, string message)
    // games.json has changed: the library is to be scanned.
    signal changed

    function refresh(): void {
        if (job !== null) stale = true;
        else start({ list: true, steps: [["list"]], token: 0, draft: "" });
    }

    // Runs manual.sh once for each of "steps", its arguments, until one fails.
    // The draft of "form" is forgotten when all have worked. Returns a token for
    // the signals, or 0 while another change is under way.
    function run(steps: var, form: string): int {
        if (busy) return 0;
        const next = { list: false, steps: steps, token: ++tokens, draft: form, done: 0 };
        // A list being read gives way.
        if (job === null) start(next);
        else queued = next;
        return next.token;
    }

    function draft(form: string, field: string): var {
        return drafts[form]?.[field];
    }

    function drafted(form: string): bool {
        return drafts[form] !== undefined;
    }

    // "text" null, or as it is saved: nothing to keep for that field.
    function keep(form: string, field: string, text: var): void {
        if (draft(form, field) === (text ?? undefined)) return;
        const fields = Object.assign({}, drafts[form]);
        if (text === null) delete fields[field];
        else fields[field] = text;
        const next = Object.assign({}, drafts);
        if (Object.keys(fields).length > 0) next[form] = fields;
        else delete next[form];
        drafts = next;
    }

    function discard(form: string): void {
        if (!drafted(form)) return;
        const next = Object.assign({}, drafts);
        delete next[form];
        drafts = next;
    }

    function start(next: var): void {
        job = next;
        step();
    }

    function step(): void {
        status = -1;
        hung = false;
        runner.command = ["setpriv", "--pdeathsig", "TERM", "--", "bash", script, "--json"]
            .concat(job.steps[job.done ?? 0]);
        runner.running = true;
        watchdog.restart();
    }

    // In plain words; what manual.sh says is plain enough for the rest.
    function words(code: int, message: string): string {
        if (hung) return "It took too long and was stopped.";
        if (code < 0 || code === 126 || code === 127) return "The program that saves your games cannot be run.";
        if (code === 75) return "Another change is still running. Try again in a moment.";
        if (code === 78)
            return "The file with your games, games.json, is damaged. Nothing was changed, and a copy of it was "
                + "kept beside it. Repair the file, or delete it to start over.";
        if (message === "") return "It did not work (exit status " + code + ").";
        return message[0].toUpperCase() + message.slice(1) + (/[.!?]$/.test(message) ? "" : ".");
    }

    // What a reply says has changed.
    function apply(args: var, reply: var): void {
        const game = reply.game;
        if (game !== undefined) {
            const next = games.slice();
            const at = next.findIndex(other => other.id === game.id);
            if (at < 0) next.push(game);
            else next[at] = game;
            games = next;
        } else if (args[0] === "remove") {
            games = games.filter(other => other.id !== reply.id);
        } else if (args[0] === "art") {
            if (games.some(other => other.id === reply.id)) {
                games = games.map(other => other.id === reply.id ? Object.assign({}, other, reply.art) : other);
            } else {
                const next = Object.assign({}, art);
                const set = {};
                for (const kind of Object.keys(reply.art))
                    if (reply.art[kind] !== "") set[kind] = reply.art[kind];
                if (Object.keys(set).length > 0) next[reply.id] = set;
                else delete next[reply.id];
                art = next;
            }
        }
    }

    // No message of manual.sh is logged: it may hold what was typed.
    function ended(): void {
        watchdog.stop();
        const run = job;
        let reply = null;
        try {
            reply = JSON.parse(output.text);
        } catch (error) {}
        const ok = !hung && status === 0 && reply?.ok === true;
        const message = ok ? "" : words(status, reply?.error?.message ?? "");
        if (run.list) {
            problem = message;
            if (ok) {
                games = reply.games;
                art = reply.art;
                loaded = true;
            }
        } else if (ok) {
            apply(run.steps[run.done], reply);
            run.done++;
            if (run.done < run.steps.length) {
                // Not from within the handler of the run which has just ended.
                Qt.callLater(step);
                return;
            }
        }
        job = null;
        if (!run.list) {
            if (run.done > 0) changed();
            if (ok) {
                discard(run.draft);
                finished(run.token, reply);
            } else {
                failed(run.token, status, message);
                stale = true;
            }
        }
        if (queued !== null) {
            const next = queued;
            queued = null;
            Qt.callLater(start, next);
            job = next;
        } else if (stale) {
            stale = false;
            Qt.callLater(refresh);
        }
    }

    Process {
        id: runner
        workingDirectory: Quickshell.env("HOME")
        stdout: StdioCollector { id: output }
        stderr: StdioCollector {}
        onExited: (exitCode, exitStatus) => root.status = exitStatus === 0 ? exitCode : -1
        // Not "exited", which is not sent when the start itself fails.
        onRunningChanged: if (!running) root.ended()
    }

    Timer {
        id: watchdog
        interval: root.limit
        onTriggered: {
            root.hung = true;
            runner.signal(9);
        }
    }
}
