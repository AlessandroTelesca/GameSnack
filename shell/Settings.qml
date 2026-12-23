import QtQuick
import Quickshell
import Quickshell.Io

// Preferences from settings.json. The file is only ever read, never written.
Scope {
    id: root

    readonly property string defaultOutput: "DP-2"
    property string output: defaultOutput
    // Whether an empty desktop turns navigation mode on by itself.
    property bool autoNavigation: true
    // Whether art may be fetched: there is a key, and it is not switched off.
    // The key itself is for artwork.sh only, which reads this file.
    property bool artworkAllowed: false
    // Counts changes of the contents of the file.
    property int revision: 0
    property var content: undefined
    // False until the first read finished, so nothing is shown on a guessed output.
    property bool ready: false

    readonly property string path: {
        const base = Quickshell.env("XDG_CONFIG_HOME");
        const dir = base && base.startsWith("/") ? base : Quickshell.env("HOME") + "/.config";
        return dir + "/gamesnack/settings.json";
    }

    // Last complaint logged: one change on disk can be reported several times.
    property string complaint: ""

    function useDefaults(reason: string, isError: bool): void {
        output = defaultOutput;
        autoNavigation = true;
        artworkAllowed = false;
        ready = true;
        if (reason === complaint) return;
        complaint = reason;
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
        if (data === null || typeof data !== "object" || Array.isArray(data)) {
            useDefaults("is not a JSON object", true);
            return;
        }
        if (data.output !== undefined && (typeof data.output !== "string" || data.output === "")) {
            useDefaults("has an \"output\" that is not a non-empty string", true);
            return;
        }
        if (data.autoNavigation !== undefined && typeof data.autoNavigation !== "boolean") {
            useDefaults("has an \"autoNavigation\" that is not true or false", true);
            return;
        }
        complaint = "";
        output = data.output ?? defaultOutput;
        autoNavigation = data.autoNavigation ?? true;
        // As artwork.sh sees it.
        artworkAllowed = typeof data.steamGridDbKey === "string" && data.steamGridDbKey.trim() !== ""
            && (data.onlineArtwork === undefined || data.onlineArtwork === true);
        ready = true;
    }

    function note(text: var): void {
        if (text === content) return;
        content = text;
        revision++;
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
            if (error === FileViewError.FileNotFound) root.useDefaults("does not exist", false);
            else root.useDefaults("cannot be read", true);
        }
    }

    // Reading at once could catch a file that is still being written.
    Timer {
        id: settle
        interval: 100
        onTriggered: file.reload()
    }

    Component.onCompleted: file.waitForJob()
}
