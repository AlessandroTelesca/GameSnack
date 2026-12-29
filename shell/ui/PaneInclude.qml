import QtQuick

// Before the first hotkey: names the file of the compositor's which is to get a
// line, and the line. "Cancel" has the focus, so that pressing twice changes nothing.
Pane {
    id: pane

    key: "include"
    title: "Add a line to " + (found?.name ?? "the compositor") + "'s config?"
    ids: ["note:what", "note:line", "note:copy", "cancel", "add"]
    start: "cancel"

    // What "check" said: {label, name, where, config, file, line, backup}; where
    // is "top" or "end".
    property var found: null
    property var go: null

    function ask(reply: var, confirmed: var): void {
        found = reply;
        go = confirmed;
    }

    function row(id: string): var {
        if (found === null) return null;
        switch (id) {
        case "note:what":
            return { kind: "note", text: "GameSnack keeps its hotkeys in " + page.short(found.file)
                + ". For " + found.name + " to read that file, this line has to go at the " + found.where + " of "
                + page.short(found.config) + ":" };
        case "note:line":
            return { kind: "note", strong: true, text: found.line };
        case "note:copy":
            return { kind: "note", text: "A copy of your config is kept as " + page.short(found.backup)
                + ". Nothing else in it changes, and your own key bindings stay in force." };
        case "cancel":
            return { kind: "button", label: "Cancel", action: "", activate: () => page.close() };
        case "add":
            return { kind: "button", label: "Add the line and set " + found.label, action: "",
                activate: () => {
                    const confirmed = go;
                    page.close();
                    confirmed();
                } };
        }
        return null;
    }
}
