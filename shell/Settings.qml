import QtQuick
import Quickshell
import Quickshell.Io

// Preferences from settings.json, and the way to change them. This only reads
// the file: backend/settings.sh, run by change(), is its only writer, and what it
// has written takes effect by the file being read again.
Scope {
    id: root

    // What a key is without a value of its own. settings.sh holds the same rules.
    readonly property var buttonDefaults: ({
        up: "up", down: "down", left: "left", right: "right",
        lb: "previousCategory", rb: "nextCategory",
        a: "accept", b: "back", x: "details", y: "favorite",
        start: "settings", guide: "nav", back: ""
    })
    // What a button can do; "" is nothing. See Controller.
    readonly property var actionNames: ["up", "down", "left", "right", "previousCategory", "nextCategory",
        "accept", "back", "details", "favorite", "settings", "nav", ""]
    // The d-pad, which cannot be changed.
    readonly property var fixedButtons: ["up", "down", "left", "right"]
    // Some button has to do each of these, or the pad could not start a game,
    // leave, or get back to the settings.
    readonly property var requiredActions: ["accept", "back", "settings"]
    readonly property var ranges: ({ cardSize: [0.7, 1.5], selectedSize: [0.7, 1.5], outline: [0, 2],
        backdrop: [0, 1] })
    // How it can look, see Theme.
    readonly property var designs: ["dms", "classic", "modern"]
    // Where the row of covers is, see Shelf.qml.
    readonly property var positions: ["bottom", "top"]
    // What happens round a selected card or button of "modern", see ui/Light.qml.
    readonly property var lights: ["circle", "glow", "still"]
    readonly property var defaults: ({
        output: "DP-2", autoNavigation: true, onlineArtwork: true, steamGridDbKey: "",
        cardSize: 1, selectedSize: null, outline: 1, backdrop: 0.5, animations: true, design: "dms",
        cardPosition: "bottom", light: "circle", sources: {}, buttons: buttonDefaults
    })

    // The values in effect.
    property string output: defaults.output
    // Whether an empty desktop turns navigation mode on by itself.
    property bool autoNavigation: true
    property bool onlineArtwork: true
    // A factor for the covers which are not selected.
    property real cardSize: 1
    // And one for the selected one, which without a value of its own follows
    // "cardSize"; "selectedSizeSet": the file has one.
    property real selectedSize: 1
    property bool selectedSizeSet: false
    // A factor on the ring round the selected cover, 0 for none.
    property real outline: 1
    // How much the pictures cover the wallpaper: 1 all of it, see Theme.
    property real backdrop: 0.5
    property bool animations: true
    // "" until the file has been read, so that what belongs to one design is not
    // made for another first (shell.qml).
    property string design: ""
    property string light: defaults.light
    property string cardPosition: defaults.cardPosition
    // Launchers which are not shown are false here; see sourceOn().
    property var sources: ({})
    // Every button with its action.
    property var buttons: buttonDefaults
    // There is a key for SteamGridDB. The key itself is for artwork.sh only,
    // which reads the file.
    property bool hasArtworkKey: false
    // Whether art may be fetched.
    readonly property bool artworkAllowed: hasArtworkKey && onlineArtwork
    // Keys of the file whose values cannot be used.
    property var ignored: []
    // Why the file as a whole cannot be used, "" if it can or there is none.
    property string fileError: ""
    // The connected outputs, for choosing one.
    readonly property var outputs: Quickshell.screens.map(screen => ({ name: screen.name, model: screen.model }))
        .concat(Object.keys(standIns).map(name => ({ name: name, model: "Test monitor" })))
    // For the tests, which have one output only: more names to choose from,
    // each drawn on the screen named after its "=", or nowhere.
    readonly property var standIns: (Quickshell.env("GAMESNACK_TEST_OUTPUTS") ?? "").split(",")
        .filter(entry => entry.includes("="))
        .reduce((map, entry) => Object.assign(map, { [entry.split("=")[0]]: entry.split("=")[1] }), {})

    // Whether settings.sh could write the file, and why not.
    property bool writable: true
    property string writeProblem: ""
    // Changes are on their way to the file.
    readonly property bool busy: queue.length > 0 || writing !== null
    // What the last write failed with, "" after one which worked.
    property string error: ""
    // The changes of change() are in the file and in effect, or could not be
    // made. "keys" are those of the changes.
    signal saved(keys: var)
    signal failed(keys: var, message: string)

    // Counts changes of the contents of the file.
    property int revision: 0
    property var digest: undefined
    // False until the first read finished, so nothing is shown on a guessed output.
    property bool ready: false
    // Another set of launchers is shown than before.
    signal sourcesEdited

    readonly property string path: {
        const base = Quickshell.env("XDG_CONFIG_HOME");
        const dir = base && base.startsWith("/") ? base : Quickshell.env("HOME") + "/.config";
        return dir + "/gamesnack/settings.json";
    }
    // The variable is for the tests.
    readonly property string script: Quickshell.env("GAMESNACK_SETTINGS_SCRIPT")
        || Quickshell.shellDir + "/../backend/settings.sh"

    // Last complaint logged: one change on disk can be reported several times.
    property string complaint: ""
    property var complained: []
    // Changes waiting to be written, and the one being written.
    property var queue: []
    property var writing: null
    property int status: -1

    // The name of the screen which shows that output.
    function screenOf(name: string): string {
        return Object.prototype.hasOwnProperty.call(standIns, name) ? standIns[name] : name;
    }

    function sourceOn(name: string): bool {
        return !Object.prototype.hasOwnProperty.call(sources, name) || sources[name] !== false;
    }

    function isObject(value: var): bool {
        return value !== null && typeof value === "object" && !Array.isArray(value);
    }

    function isKey(value: var): bool {
        return typeof value === "string" && /^[A-Za-z0-9._~+\/=-]{0,200}$/.test(value.trim());
    }

    function isSourceName(name: string): bool {
        return /^[a-z0-9][a-z0-9_-]*$/.test(name);
    }

    function buttonEntry(name: string, action: var): bool {
        return Object.prototype.hasOwnProperty.call(buttonDefaults, name) && actionNames.includes(action)
            && (!fixedButtons.includes(name) || action === buttonDefaults[name]);
    }

    // Whether a value of the file can be used.
    function valid(key: string, value: var): bool {
        switch (key) {
        case "output":
            return typeof value === "string" && value !== "";
        case "autoNavigation":
        case "onlineArtwork":
        case "animations":
            return typeof value === "boolean";
        case "design":
            return designs.includes(value);
        case "steamGridDbKey":
            return value === null || isKey(value);
        case "light":
            return lights.includes(value);
        case "cardPosition":
            return positions.includes(value);
        case "selectedSize":
            if (value === null) return true;
        // falls through
        case "cardSize":
        case "outline":
        case "backdrop":
            return typeof value === "number" && value >= ranges[key][0] && value <= ranges[key][1];
        case "sources":
            return isObject(value)
                && Object.keys(value).every(name => isSourceName(name) && typeof value[name] === "boolean");
        case "buttons": {
            if (!isObject(value) || !Object.keys(value).every(name => buttonEntry(name, value[name]))) return false;
            const map = Object.values(Object.assign({}, buttonDefaults, value));
            return requiredActions.every(action => map.includes(action));
        }
        }
        return false;
    }

    // Takes the values over. What is the same as before stays as it is, so that
    // nothing bound to it notices.
    function adopt(data: var, bad: var): void {
        const value = key => data[key] !== undefined && !bad.includes(key) ? data[key] : defaults[key];
        const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
        const off = map => Object.keys(map).filter(name => map[name] === false).sort();
        output = value("output");
        autoNavigation = value("autoNavigation");
        // Anything but true in the file means off, as for artwork.sh: a slip
        // must not send what was meant to be switched off.
        onlineArtwork = data.onlineArtwork === undefined || data.onlineArtwork === true;
        cardSize = value("cardSize");
        const chosen = value("selectedSize");
        selectedSizeSet = chosen !== null;
        selectedSize = selectedSizeSet ? chosen : cardSize;
        outline = value("outline");
        cardPosition = value("cardPosition");
        light = value("light");
        backdrop = value("backdrop");
        animations = value("animations");
        design = value("design");
        const key = value("steamGridDbKey");
        hasArtworkKey = typeof key === "string" && key.trim() !== "";
        const map = Object.assign({}, buttonDefaults, value("buttons"));
        if (!same(map, buttons)) buttons = map;
        const shown = value("sources");
        const edited = ready && !same(off(shown), off(sources));
        if (!same(shown, sources)) sources = shown;
        if (!same(bad, ignored)) ignored = bad;
        ready = true;
        if (edited) sourcesEdited();
    }

    function useDefaults(reason: string, isError: bool): void {
        fileError = isError ? reason : "";
        adopt({}, []);
        if (reason === complaint) return;
        complaint = reason;
        complained = [];
        const line = "gamesnack: settings: " + path + " " + reason + ", using defaults";
        if (isError) console.warn(line);
        else console.info(line);
    }

    // Parsed here rather than with JsonAdapter, which keeps the previous values
    // when the file turns malformed or a key is removed.
    function apply(text: string): void {
        let data;
        try {
            data = JSON.parse(text);
        } catch (error) {
            useDefaults("is not valid JSON", true);
            return;
        }
        if (!isObject(data)) {
            useDefaults("is not a JSON object", true);
            return;
        }
        fileError = "";
        complaint = "";
        // What "glow" has replaced, which is no mistake of the file's.
        if (data.light === "pulse" || data.light === "breathe") data.light = "glow";
        // One bad value costs only itself. The line names the key, never the
        // value.
        const bad = Object.keys(defaults).filter(key => data[key] !== undefined && !valid(key, data[key]));
        for (const key of bad) {
            if (complained.includes(key)) continue;
            console.warn("gamesnack: settings: " + path + " has an invalid \"" + key + "\", "
                + (key === "onlineArtwork" ? "taken as false" : "using its default"));
        }
        complained = bad;
        adopt(data, bad);
    }

    function note(text: var): void {
        // Not the text, which holds the key.
        const next = text === null ? null : Qt.md5(text);
        if (next === digest) return;
        digest = next;
        revision++;
        check();
    }

    // Changes the file: {key: value}, with null to remove a key; in "sources" and
    // "buttons" the entries are merged into what is there. Returns false, and
    // emits "failed", if a value is bad. Otherwise "saved" or "failed" follows.
    // Changes in quick succession are written as one.
    function change(patch: var): bool {
        if (!isObject(patch)) return false;
        // JSON would make null of NaN, which removes the key.
        const copy = JSON.parse(JSON.stringify(patch,
            (name, value) => typeof value === "number" && !isFinite(value) ? "not a number" : value));
        if (Object.keys(copy).length === 0) return false;
        for (const key of Object.keys(copy)) {
            const value = copy[key];
            const known = Object.prototype.hasOwnProperty.call(defaults, key);
            let fine = known && (value === null || valid(key, value));
            if (known && isObject(value) && key === "sources")
                fine = Object.keys(value).every(name => isSourceName(name)
                    && (value[name] === null || typeof value[name] === "boolean"));
            // The map as a whole is for settings.sh to check.
            if (known && isObject(value) && key === "buttons")
                fine = Object.keys(value).every(name => value[name] === null
                    ? Object.prototype.hasOwnProperty.call(buttonDefaults, name) : buttonEntry(name, value[name]));
            if (!fine) {
                refuse(Object.keys(copy), known ? "bad value for " + key : "unknown setting");
                return false;
            }
        }
        const next = queue.slice();
        const last = next.length > 0 ? join(next[next.length - 1], copy) : null;
        if (last === null) next.push(copy);
        else next[next.length - 1] = last;
        queue = next;
        if (writing === null && !delay.running) delay.start();
        return true;
    }

    // Two changes as one, or null if one change cannot say both.
    function join(first: var, second: var): var {
        const result = Object.assign({}, first);
        for (const key of Object.keys(second)) {
            const value = second[key];
            if ((key === "sources" || key === "buttons") && isObject(value)
                    && Object.prototype.hasOwnProperty.call(first, key)) {
                // Removing all entries and then setting some takes two.
                if (first[key] === null) return null;
                result[key] = Object.assign({}, first[key], value);
            } else {
                result[key] = value;
            }
        }
        return result;
    }

    function refuse(keys: var, message: string): void {
        error = message;
        console.warn("gamesnack: settings: not saved: " + message);
        failed(keys, message);
    }

    function writeNext(): void {
        if (writing !== null || queue.length === 0) return;
        const next = queue.slice();
        writing = next.shift();
        queue = next;
        status = -1;
        writer.stdinEnabled = true;
        writer.running = true;
        watchdog.restart();
    }

    function wrote(): void {
        watchdog.stop();
        const keys = Object.keys(writing);
        let reply = null;
        try {
            reply = JSON.parse(written.text);
        } catch (error) {}
        // What is there now, whether it worked or not. The watch may have been
        // lost, or never have been there.
        file.watchChanges = false;
        file.watchChanges = true;
        file.reload();
        file.waitForJob();
        writing = null;
        check();
        if (status === 0 && reply?.ok === true) {
            error = "";
            saved(keys);
        } else {
            refuse(keys, reply?.error?.message ?? "settings.sh failed (exit status " + status + ")");
        }
        if (queue.length > 0) delay.restart();
    }

    // Whether the file can be written, which "writable" then tells.
    function check(): void {
        if (checker.running) recheck.start();
        else checker.running = true;
    }

    FileView {
        id: file
        path: root.path
        blockLoading: true
        watchChanges: true
        printErrors: false
        onFileChanged: settle.restart()
        onLoaded: {
            root.apply(text());
            root.note(text());
        }
        onLoadFailed: error => {
            root.note(null);
            if (error === FileViewError.FileNotFound) {
                root.useDefaults("does not exist", false);
                // A file made later is only noticed if its directory is there.
                if (!makeDirectory.running) makeDirectory.running = true;
            } else {
                root.useDefaults("cannot be read", true);
            }
        }
    }

    // Reading at once could catch a file that is still being written. The watch
    // is set up again in case the file has been replaced.
    Timer {
        id: settle
        interval: 100
        onTriggered: {
            file.watchChanges = false;
            file.watchChanges = true;
            file.reload();
            // It may only be the mode that changed.
            root.check();
        }
    }

    // Exits with 0 if the directory had to be made.
    Process {
        id: makeDirectory
        command: ["bash", "-c", "[ -d \"$1\" ] && exit 1; exec mkdir -p -m 700 -- \"$1\"", "bash",
            root.path.slice(0, root.path.lastIndexOf("/"))]
        stderr: StdioCollector {}
        onExited: code => {
            if (code === 0) settle.restart();
        }
    }

    // A slider changes faster than the file needs to.
    Timer {
        id: delay
        interval: 100
        onTriggered: root.writeNext()
    }

    // The change goes to stdin: it may hold the key, which must not show in a
    // command line.
    Process {
        id: writer
        command: ["setpriv", "--pdeathsig", "TERM", "--", "bash", root.script, "--json", "set"]
        stdout: StdioCollector { id: written }
        stderr: StdioCollector {}
        onStarted: {
            write(JSON.stringify(root.writing));
            stdinEnabled = false;
        }
        onExited: (exitCode, exitStatus) => root.status = exitStatus === 0 ? exitCode : -1
        // Not "exited", which is not sent when the start itself fails.
        onRunningChanged: if (!running) root.wrote()
    }

    // settings.sh waits 10 s for its lock.
    Timer {
        id: watchdog
        interval: 20000
        onTriggered: writer.signal(9)
    }

    Process {
        id: checker
        command: ["setpriv", "--pdeathsig", "TERM", "--", "bash", root.script, "--json", "check"]
        stdout: StdioCollector { id: checked }
        stderr: StdioCollector {}
        onExited: (exitCode, exitStatus) => {
            let reply = null;
            try {
                reply = JSON.parse(checked.text);
            } catch (error) {}
            // Unknown: a write will tell.
            root.writable = reply?.writable ?? true;
            root.writeProblem = reply?.reason ?? "";
        }
    }

    Timer {
        id: recheck
        interval: 200
        onTriggered: root.check()
    }

    Component.onCompleted: file.waitForJob()
}
