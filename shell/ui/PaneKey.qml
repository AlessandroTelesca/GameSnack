import QtQuick

// Entry of the key for SteamGridDB. What is typed is in session.entry, which
// goes to the settings and nowhere else, and is forgotten on the way out.
Pane {
    id: pane

    key: "key"
    title: "SteamGridDB API key"
    ids: ["field", "reveal", "save", "cancel", "note:paste"]
    start: "field"

    property bool revealed: false
    property string problem

    // A problem is over with the next change.
    readonly property Connections typing: Connections {
        target: pane.page.session.entry
        function onTextChanged(): void {
            pane.problem = "";
        }
    }

    function opened(): void {
        revealed = false;
        problem = "";
        page.session.beginEntry("key/field", "", true);
    }

    function closed(): void {
        page.session.endEntry();
        revealed = false;
    }

    function save(): void {
        const key = page.session.entry.text.trim();
        if (key === "") {
            problem = "Nothing has been entered.";
        } else if (!page.prefs.isKey(key)) {
            problem = "That is not a key: up to 200 letters, digits and . _ ~ + / = - only.";
        } else {
            page.prefs.change({ steamGridDbKey: key });
            page.close();
        }
    }

    function row(id: string): var {
        switch (id) {
        case "field":
            return { kind: "field", masked: true, placeholder: "Paste your key", warning: problem !== "",
                activate: () => save() };
        case "reveal":
            return { kind: "switch", label: "Show what is typed", on: revealed, set: on => revealed = on };
        case "save":
            return { kind: "button", label: "Save", action: "", enabled: page.prefs.writable, activate: () => save() };
        case "cancel":
            return { kind: "button", label: "Cancel", action: "", activate: () => page.close() };
        case "note:paste":
            return { kind: "note", warning: problem !== "",
                text: problem !== "" ? problem : "Paste with Ctrl+V. A gamepad cannot enter text." };
        }
        return null;
    }
}
