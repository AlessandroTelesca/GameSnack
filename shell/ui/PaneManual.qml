import QtQuick
import Quickshell

// For who adds the line to the compositor's config himself: which file is
// GameSnack's, which line loads it, and whether the config does so. All of it is
// what hotkeys.sh says, whatever the compositor.
Pane {
    id: pane

    key: "manual"
    title: "Add the line yourself"
    start: "copy"

    // The PaneBehaviour, which runs what is asked for here.
    required property var behaviour
    readonly property var info: behaviour.info
    readonly property string file: info?.file.split("/").pop() ?? ""
    // A combination is set, so there is something to add the line for.
    readonly property string bound: behaviour.actions.find(action => info?.binds[action].key !== "") ?? ""

    property bool copied: false
    property bool checked: false
    property string problem

    ids: info === null ? [] : ["note:file", "note:line", "note:where"].concat(
        !info.included && info.blocked !== "" ? ["note:blocked"] : [],
        ["note:state", "copy", "check"],
        !info.included && info.blocked === "" && bound !== "" ? ["add"] : [],
        ["back", "note:own"], behaviour.actions.map(action => "note:command:" + action))

    function opened(): void {
        copied = false;
        checked = false;
        problem = "";
    }

    function row(id: string): var {
        if (info === null) return null;
        if (id.startsWith("note:command:"))
            return { kind: "note", strong: true, text: info.command + " " + id.slice(13) };
        switch (id) {
        case "note:file":
            return { kind: "note", text: "GameSnack keeps its hotkeys in " + info.file + " and creates and edits "
                + "only that file. Your " + info.name + " config has to load it. Put this line anywhere your setup "
                + "loads config from:" };
        case "note:line":
            return { kind: "note", strong: true, text: info.manualLine };
        case "note:where":
            return { kind: "note", text: "For example at the " + info.where + " of " + info.config + ". " + info.why };
        case "note:blocked":
            return { kind: "note", text: page.short(info.blocked) + "." };
        case "note:state":
            if (problem !== "") return { kind: "note", warning: true, text: problem };
            return { kind: "note", warning: !info.included, strong: info.included,
                text: info.included ? "Your config loads " + file + " now. The hotkeys work."
                    : (checked ? "Checked: your" : "Your") + " config does not load " + file + " yet." };
        case "copy":
            return { kind: "button", label: "Copy the line", action: "", detail: copied ? "Copied." : "",
                activate: () => {
                    Quickshell.clipboardText = info.manualLine;
                    copied = true;
                } };
        case "check":
            return { kind: "button", label: "Check again", action: "", enabled: !page.hotkeys.busy,
                activate: () => {
                    checked = false;
                    problem = "";
                    behaviour.ask("", "reload", null);
                } };
        case "add":
            return { kind: "button", label: "Add the line for me", action: "", enabled: !page.hotkeys.busy,
                detail: "To " + page.short(info.config) + ", a copy of which is kept.",
                activate: () => behaviour.set(bound, info.binds[bound].key, true, false) };
        case "back":
            return { kind: "button", label: "Back", action: "", activate: () => page.close() };
        case "note:own":
            return { kind: "note", text: "If you would rather write the key bindings yourself, these are the "
                + "commands:" };
        }
        return null;
    }
}
