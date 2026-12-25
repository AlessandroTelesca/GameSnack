import QtQuick
import Quickshell
import Quickshell.Io
import "ui/Dms.js" as Parse

// What DankMaterialShell has set: its colours, whether it is light or dark, and
// from its settings the corners and the type. Exists only for the design "dms";
// the files are only read, and followed as they change, appear and go. What
// cannot be used is null, and the design takes its own (ui/Dms.js).
Scope {
    id: root

    readonly property var values: ({ colors: colorsFile.data, session: sessionFile.data, settings: settingsFile.data })

    // Whose colours are not the ones drawn, "" if they are.
    readonly property string problem: {
        if (colorsFile.data === null) return colorsFile.path + (colorsFile.absent ? " is not there" : " cannot be used");
        const mode = sessionFile.data?.isLightMode === true ? "light" : "dark";
        return Parse.colours(colorsFile.data, mode) === null
            ? colorsFile.path + " has no usable " + mode + " colours" : "";
    }
    // Later, as the files are read one after another at the start.
    onProblemChanged: Qt.callLater(complain)
    property string complaint: ""

    function complain(): void {
        if (problem === complaint) return;
        complaint = problem;
        if (problem === "") return;
        const line = "gamesnack: design: " + problem + ", using colours of its own";
        // Without DankMaterialShell there is nothing wrong.
        if (colorsFile.absent) console.info(line);
        else console.warn(line);
    }

    function place(variable: string, fallback: string): string {
        const base = Quickshell.env(variable);
        return (base && base.startsWith("/") ? base : Quickshell.env("HOME") + fallback) + "/DankMaterialShell/";
    }

    component Followed: Scope {
        id: file

        required property string path
        // The JSON object in it, or null.
        property var data: null
        property bool absent: false
        property bool failed: false
        // Read again once before it is given up: it may be half written.
        property bool doubted: false
        readonly property alias view: view

        function apply(text: string): void {
            let found = null;
            try {
                found = JSON.parse(text);
            } catch (error) {}
            absent = false;
            failed = false;
            if (Parse.isObject(found)) {
                doubted = false;
                data = found;
            } else if (doubted) {
                data = null;
            } else {
                doubted = true;
                settle.restart();
            }
        }

        FileView {
            id: view
            path: file.path
            blockLoading: true
            watchChanges: true
            printErrors: false
            onFileChanged: {
                file.doubted = false;
                settle.restart();
            }
            onLoaded: file.apply(text())
            onLoadFailed: error => {
                file.absent = error === FileViewError.FileNotFound;
                file.failed = true;
                file.data = null;
            }
        }

        // As in Settings.qml: not at once, and with the watch set up anew.
        Timer {
            id: settle
            interval: 150
            onTriggered: {
                view.watchChanges = false;
                view.watchChanges = true;
                view.reload();
            }
        }

        // A file which is not there, perhaps with its directory, cannot be
        // watched, and no directory is to be made for it: look again.
        Timer {
            interval: 3000
            repeat: true
            running: file.failed
            onTriggered: {
                view.watchChanges = false;
                view.watchChanges = true;
                view.reload();
            }
        }
    }

    Followed {
        id: colorsFile
        path: root.place("XDG_CACHE_HOME", "/.cache") + "dms-colors.json"
    }

    Followed {
        id: sessionFile
        path: root.place("XDG_STATE_HOME", "/.local/state") + "session.json"
    }

    Followed {
        id: settingsFile
        path: root.place("XDG_CONFIG_HOME", "/.config") + "settings.json"
    }

    // Before anything is drawn, or it would be drawn in other colours first.
    Component.onCompleted: {
        colorsFile.view.waitForJob();
        sessionFile.view.waitForJob();
        settingsFile.view.waitForJob();
        complain();
    }
}
