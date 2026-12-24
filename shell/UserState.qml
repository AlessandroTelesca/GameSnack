import QtQuick
import Quickshell
import Quickshell.Io

// state.json: favorites, hidden games, own order and launch history. Only the
// shell writes it, and only after a change. (Not "State", which QtQuick has.)
Scope {
    id: root

    readonly property string directory: {
        const base = Quickshell.env("XDG_DATA_HOME");
        return (base && base.startsWith("/") ? base : Quickshell.env("HOME") + "/.local/share") + "/gamesnack";
    }
    readonly property string path: directory + "/state.json"

    // What the file says, with what has changed since. Replaced as a whole on
    // every change; keys which are not ours are carried along.
    property var document: ({})
    readonly property var favorites: ids(document.favorites)
    readonly property var hidden: ids(document.hidden)
    readonly property var order: ids(document.order)
    // GameSnack is put away, only its handle is left. ("hidden" are games.)
    readonly property bool putAway: document.putAway === true
    // The file has been read, or it is clear that there is nothing to read.
    property bool ready: false

    readonly property int historyLimit: 500

    // The text of the file as last seen or written, null without a file.
    property var seen: null
    // There are changes which are not in the file.
    property bool unsaved: false
    // The file cannot be read or moved aside: it is not touched.
    property bool blocked: false
    // The last write failed.
    property bool failed: false
    // Whether the invalid file being moved aside is to be replaced by what we have.
    property bool restore: false
    property string complaint: ""

    // The document changed, by us or from outside; everything derived from it is
    // up to date by now.
    signal edited

    function isObject(value: var): bool {
        return value !== null && typeof value === "object" && !Array.isArray(value);
    }

    function ids(value: var): var {
        return Array.isArray(value) ? Array.from(new Set(value.filter(id => typeof id === "string"))) : [];
    }

    function launched(id: string): var {
        const history = document.history;
        const entry = isObject(history) && Object.prototype.hasOwnProperty.call(history, id) ? history[id] : null;
        return isObject(entry) ? entry : {};
    }

    function lastLaunch(id: string): real {
        const last = launched(id).last;
        return Number.isFinite(last) && last > 0 ? Math.floor(last) : 0;
    }

    function launchCount(id: string): int {
        const count = launched(id).count;
        return Number.isFinite(count) && count > 0 ? Math.floor(count) : 0;
    }

    function setFavorite(id: string, on: bool): void {
        setMember("favorites", id, on);
    }

    function setHidden(id: string, on: bool): void {
        setMember("hidden", id, on);
    }

    function setMember(key: string, id: string, on: bool): void {
        const list = ids(document[key]);
        if (id === "" || list.includes(id) === on) return;
        change(key, on ? list.concat(id) : list.filter(other => other !== id));
    }

    function setPutAway(on: bool): void {
        if (on !== putAway) change("putAway", on);
    }

    function setOrder(list: var): void {
        if (JSON.stringify(list) !== JSON.stringify(order)) change("order", list);
    }

    function recordLaunch(id: string): void {
        // Assigning it would not make a key.
        if (id === "" || id === "__proto__") return;
        const history = Object.assign({}, isObject(document.history) ? document.history : {});
        history[id] = Object.assign({}, launched(id), {
            last: Math.floor(Date.now() / 1000),
            count: launchCount(id) + 1
        });
        const names = Object.keys(history);
        if (names.length > historyLimit) {
            const age = name => Number(history[name]?.last) || 0;
            names.filter(name => name !== id).sort((a, b) => age(a) - age(b))
                .slice(0, names.length - historyLimit).forEach(name => delete history[name]);
        }
        change("history", history);
    }

    function change(key: string, value: var): void {
        const next = Object.assign({ version: 1 }, document);
        next[key] = value;
        document = next;
        unsaved = true;
        // The first change is written at once, as SIGTERM ends Quickshell without
        // a chance to do it later; those which follow within 200 ms go out
        // together.
        if (!pacing.running) {
            write();
            pacing.start();
        }
        edited();
    }

    function write(): void {
        if (!unsaved || blocked || mover.running) return;
        if (failed) {
            probe.running = true;
            return;
        }
        // What is there now: a file nobody has read must not be overwritten, and
        // FileView skips a write of what it believes to be there already.
        file.reload();
        file.waitForJob();
        if (blocked || mover.running) return;
        const text = JSON.stringify(document, null, 1) + "\n";
        if (text === seen) {
            unsaved = false;
            return;
        }
        file.before = seen;
        seen = text;
        file.setText(text);
    }

    function complain(reason: string): void {
        if (reason === complaint) return;
        complaint = reason;
        console.warn("gamesnack: state: " + path + " " + reason);
    }

    // The document in a text, or null if it is not one.
    function parse(text: string): var {
        if (text.trim() === "") return {};
        try {
            const data = JSON.parse(text);
            return isObject(data) ? data : null;
        } catch (error) {
            return null;
        }
    }

    // The file was read: text, or null if there is none.
    function consider(text: var): void {
        // It is gone on purpose.
        if (mover.running) return;
        const wasBlocked = blocked;
        blocked = false;
        if (text === seen && !wasBlocked) return;
        const data = text === null ? {} : parse(text);
        if (data === null) {
            moveAside();
            return;
        }
        seen = text;
        // Ours is newer, and will replace it.
        if (unsaved && !wasBlocked) return;
        unsaved = false;
        adopt(data);
    }

    function adopt(data: var): void {
        const wrong = ["favorites", "hidden", "order"]
            .filter(key => data[key] !== undefined && !Array.isArray(data[key]));
        if (data.history !== undefined && !isObject(data.history)) wrong.push("history");
        if (wrong.length > 0) console.warn("gamesnack: state: " + path + " has unusable " + wrong.join(", ") + ", ignored");
        complaint = "";
        document = data;
        edited();
    }

    function moveAside(): void {
        if (mover.running) return;
        restore = Object.keys(document).length > 0;
        mover.running = true;
    }

    Component.onCompleted: {
        file.waitForJob();
        ready = true;
        prepare.running = true;
    }

    Component.onDestruction: write()

    FileView {
        id: file

        // What "seen" was before the write under way.
        property var before: null

        path: root.path
        blockLoading: true
        blockWrites: true
        watchChanges: true
        printErrors: false
        onFileChanged: settle.restart()
        onLoaded: root.consider(text())
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) {
                root.consider(null);
                return;
            }
            root.blocked = true;
            root.complain("cannot be read, changes are kept in memory only");
        }
        onSaved: {
            root.unsaved = false;
            root.failed = false;
            root.complaint = "";
            // A new file gets the usual permissions, later ones keep these.
            if (before === null) Quickshell.execDetached(["chmod", "600", "--", root.path]);
        }
        onSaveFailed: {
            root.seen = before;
            root.failed = true;
            root.complain("cannot be written, changes are kept in memory only");
        }
    }

    // Changes from outside, such as by a GameSnack in another session.
    Timer {
        id: settle
        interval: 300
        onTriggered: {
            file.watchChanges = false;
            file.watchChanges = true;
            file.reload();
        }
    }

    Timer {
        id: pacing
        interval: 200
        onTriggered: {
            // After a failure only the next change tries again.
            if (!root.unsaved || root.failed || root.blocked) return;
            root.write();
            restart();
        }
    }

    // The directory, private, and a file which is private too. Exits with 0 if
    // the directory had to be made: the watch has to be set up again then.
    Process {
        id: prepare
        command: ["bash", "-c", "made=1; [[ -d $1 ]] || { mkdir -p -m 700 -- \"$1\" && made=0; }; "
            + "[[ ! -f $2 || $(stat -c %a -- \"$2\") == ?00 ]] || chmod go-rwx -- \"$2\"; exit $made",
            "bash", root.directory, root.path]
        stderr: StdioCollector {}
        onExited: code => {
            if (code === 0) settle.restart();
        }
    }

    // After a failed write: whether another one is worth it. Quickshell logs a
    // line for every write which fails.
    Process {
        id: probe
        command: ["bash", "-c", "mkdir -p -m 700 -- \"$1\" && [[ -w $1 && ( ! -e $2 || -w $2 ) ]]",
            "bash", root.directory, root.path]
        stderr: StdioCollector {}
        onExited: code => {
            if (code !== 0) return;
            root.failed = false;
            root.write();
        }
    }

    // Keeps an invalid file, the three latest of them.
    Process {
        id: mover
        command: ["bash", "-c", "kept=$1.corrupt-$(date +%Y%m%d-%H%M%S-%N); mv -T -- \"$1\" \"$kept\" || exit 1; "
            + "printf %s \"${kept##*/}\"; all=(\"$1\".corrupt-*); "
            + "((${#all[@]} <= 3)) || rm -f -- \"${all[@]:0:${#all[@]}-3}\"",
            "bash", root.path]
        stdout: StdioCollector { id: kept }
        stderr: StdioCollector {}
        onExited: code => {
            if (kept.text === "") {
                root.blocked = true;
                root.complain("is not a JSON object and cannot be moved aside, changes are kept in memory only");
                return;
            }
            console.warn("gamesnack: state: " + root.path + " is not a JSON object, kept as " + kept.text
                + (root.restore ? "" : ", starting empty"));
            root.seen = null;
            if (root.restore) root.unsaved = true;
            // Not before this process counts as ended.
            Qt.callLater(root.write);
        }
    }
}
