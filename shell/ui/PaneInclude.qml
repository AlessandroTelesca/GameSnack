import QtQuick

// Before the first hotkey: names the file of the compositor's which is to get a
// line, and the line, or why it cannot get it. "Cancel" has the focus, so that
// pressing twice changes nothing.
Pane {
    id: pane

    key: "include"
    readonly property bool blocked: (found?.blocked ?? "") !== ""
    title: blocked ? "Add the line yourself?" : "Add a line to " + (found?.name ?? "the compositor") + "'s config?"
    ids: blocked ? ["note:what", "cancel", "self"] : ["note:what", "note:line", "note:copy", "cancel", "add", "self"]
    start: "cancel"

    // What "check" said: {label, name, where, blocked, config, file, line,
    // backup}; where is "top" or "end", blocked why the line cannot be added.
    property var found: null
    property var go: null
    property var own: null

    function ask(reply: var, confirmed: var, byHand: var): void {
        found = reply;
        go = confirmed;
        own = byHand;
    }

    function row(id: string): var {
        if (found === null) return null;
        switch (id) {
        case "note:what":
            if (blocked)
                return { kind: "note", text: "GameSnack keeps its hotkeys in " + page.short(found.file)
                    + ". It cannot add the line which loads that file to your config: "
                    + page.short(found.blocked) + "." };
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
        case "self":
            return { kind: "button", label: "I'll do it myself", action: "",
                activate: () => {
                    const byHand = own;
                    page.close();
                    byHand();
                } };
        }
        return null;
    }
}
