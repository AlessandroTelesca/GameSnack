import QtQuick
import Quickshell
import Quickshell.Io

// The games of library.json, which the scanner replaces atomically. It is only
// read. What is shown of it, and what is selected, is up to the users.
Scope {
    id: root

    // Valid entries, most recently played first, then by title. Replaced as a
    // whole, and only when something differs.
    property var games: []
    // False until the first read finished.
    property bool ready: false

    readonly property string directory: {
        const base = Quickshell.env("XDG_CACHE_HOME");
        return (base && base.startsWith("/") ? base : Quickshell.env("HOME") + "/.cache") + "/gamesnack";
    }
    readonly property string path: directory + "/library.json"

    property string signature: "[]"
    // Last complaint logged: one change on disk can be reported several times.
    property string complaint: ""

    // For after the file has been replaced: the watch misses it if the directory
    // was not there when it started.
    function reload(): void {
        settle.restart();
    }

    function complain(reason: string, isError: bool): void {
        if (reason === complaint) return;
        complaint = reason;
        const line = "gamesnack: library: " + path + " " + reason;
        if (isError) console.warn(line);
        else console.info(line);
    }

    function publish(list: var): void {
        const next = JSON.stringify(list);
        if (next !== signature) {
            signature = next;
            games = list;
            console.info("gamesnack: library: " + list.length + " games");
        }
        ready = true;
    }

    function keep(reason: string): void {
        complain(reason + ", keeping the last list", true);
        ready = true;
    }

    // The entry with every field of its type, or null without an id or a title.
    function entry(raw: var): var {
        const text = value => typeof value === "string" ? value : "";
        const number = value => Number.isFinite(value) && value > 0 ? Math.floor(value) : 0;
        const file = value => text(value).startsWith("/") ? value : "";
        if (raw === null || typeof raw !== "object" || Array.isArray(raw)) return null;
        const id = text(raw.id);
        const title = text(raw.title).replace(/\s+/g, " ").trim();
        if (id === "" || title === "") return null;
        return {
            id: id,
            source: text(raw.source),
            title: title,
            lastPlayed: number(raw.lastPlayed),
            playtimeMin: number(raw.playtimeMin),
            cover: file(raw.cover),
            hero: file(raw.hero),
            logo: file(raw.logo),
            launch: Array.isArray(raw.launch) && raw.launch.every(part => typeof part === "string") ? raw.launch : []
        };
    }

    function apply(text: string): void {
        let data;
        try {
            data = JSON.parse(text);
        } catch (error) {
            keep("is not valid JSON");
            return;
        }
        if (!Array.isArray(data)) {
            keep("is not a JSON array");
            return;
        }
        const list = [];
        const ids = new Set();
        for (const raw of data) {
            const game = entry(raw);
            if (game === null || ids.has(game.id)) continue;
            ids.add(game.id);
            list.push(game);
        }
        const skipped = data.length - list.length;
        if (skipped > 0) complain("has invalid or repeated entries, skipped: " + skipped, false);
        else complaint = "";
        list.sort((a, b) => b.lastPlayed - a.lastPlayed || a.title.localeCompare(b.title) || a.id.localeCompare(b.id));
        publish(list);
    }

    // A file that appears later is only noticed if its directory is there when the
    // watch starts. It is ours, the cache of GameSnack, so it can be created.
    // Exits with 0 if it had to be.
    Process {
        id: makeDirectory
        command: ["bash", "-c", "[ -d \"$1\" ] && exit 1; exec mkdir -p -- \"$1\"", "bash", root.directory]
        onExited: code => {
            if (code === 0) settle.restart();
        }
    }

    FileView {
        id: file
        path: root.path
        watchChanges: true
        printErrors: false
        onFileChanged: settle.restart()
        onLoaded: root.apply(text())
        onLoadFailed: error => {
            if (error !== FileViewError.FileNotFound) {
                root.keep("cannot be read");
                return;
            }
            root.complain("does not exist", false);
            root.publish([]);
            // Not there yet, or removed, and the watch with it.
            makeDirectory.running = true;
        }
    }

    // Reading at once could catch a file that is still being written. The watch
    // is set up again in case it was lost with what it watched.
    Timer {
        id: settle
        interval: 100
        onTriggered: {
            file.watchChanges = false;
            file.watchChanges = true;
            file.reload();
        }
    }
}
