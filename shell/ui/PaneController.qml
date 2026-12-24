import QtQuick
import Quickshell

// What each button of a gamepad does, listed by action: choose one, then press
// the button which is to do it.
Pane {
    id: pane

    key: "controller"
    title: "Controller"

    readonly property var controller: page.controller
    readonly property var actions: ["accept", "back", "details", "favorite", "previousCategory", "nextCategory",
        "settings", "nav"]
    readonly property var names: ({
        accept: "Play / choose", back: "Back", details: "Details", favorite: "Favorite",
        previousCategory: "Previous category", nextCategory: "Next category", settings: "Settings",
        nav: "Navigation mode", up: "Up", down: "Down", left: "Left", right: "Right"
    })
    readonly property var buttonNames: ({
        a: "A", b: "B", x: "X", y: "Y", lb: "LB", rb: "RB", start: "Start", back: "Back button", guide: "Guide"
    })
    readonly property var buttons: page.value("buttons")
    // The variable is for the tests.
    readonly property int limit: Number(Quickshell.env("GAMESNACK_CAPTURE_MS")) || 10000

    // The action which waits for its button, "" if none does.
    property string action
    // What there is to say, below the row of which action.
    property string told
    property string message
    property bool bad

    waiting: action !== ""

    // What was said is over once the section is left.
    readonly property bool inSight: page.pane === pane
    onInSightChanged: if (!inSight) told = ""

    ids: ["note:intro"].concat(actions.map(action => "action:" + action), ["all"])

    function holders(action: string): var {
        return Object.keys(buttonNames).filter(name => buttons[name] === action);
    }

    function defaultOf(action: string): string {
        return Object.keys(buttonNames).find(name => page.prefs.buttonDefaults[name] === action);
    }

    function changed(action: string): bool {
        const found = holders(action);
        return found.length !== 1 || found[0] !== defaultOf(action);
    }

    function tell(about: string, text: string, isBad: bool): void {
        told = about;
        message = text;
        bad = isBad;
    }

    function capture(next: string): void {
        if (page.session.padCount === 0) {
            tell(next, "No gamepad is connected.", true);
            return;
        }
        action = next;
        tell(next, "Press a button on the gamepad (not the d-pad). To cancel, press Esc or wait "
            + Math.round(limit / 1000) + " s.", false);
        controller.capturing = true;
        timeout.restart();
        if (!controller.mayAct) lost.restart();
    }

    function cancel(): void {
        stop("");
    }

    // Ends the wait. why: "" when the user moves on.
    function stop(why: string): void {
        if (action === "") return;
        const about = action;
        action = "";
        controller.capturing = false;
        timeout.stop();
        lost.stop();
        tell(why === "" ? "" : about, why, true);
    }

    // Makes "patch" of the map, unless that leaves no button for what has to
    // have one. "text" says what it did.
    function change(about: string, patch: var, text: string): void {
        const next = Object.assign({}, buttons, patch);
        const without = page.prefs.requiredActions.find(action => !Object.values(next).includes(action));
        if (without !== undefined) {
            tell(about, "Not changed: a button is needed for “" + names[without] + "”. Choose another one.", true);
            return;
        }
        page.putButtons(patch);
        tell(about, text, false);
    }

    // The pressed button gets the action, and what it did goes to the button
    // which gives it up.
    function give(target: string, name: string): void {
        if (buttons[name] === target) {
            tell(target, buttonNames[name] + " already does this.", false);
            return;
        }
        const given = holders(target)[0];
        const before = buttons[name];
        const patch = { [name]: target };
        if (given !== undefined) patch[given] = before;
        change(target, patch, said(target, name, given, before));
    }

    // What has happened once "target" is on the button "name", which did
    // "before", and "given" has taken that over.
    function said(target: string, name: string, given: var, before: string): string {
        const text = names[target] + " is now on " + buttonNames[name] + ".";
        if (given !== undefined)
            return text + " " + (before === "" ? buttonNames[given] + " now does nothing."
                : names[before] + " moved to " + buttonNames[given] + ".");
        if (before === "" || before === target) return text;
        const rest = holders(before).filter(other => other !== name)[0];
        return text + " " + names[before]
            + (rest === undefined ? " has no button now." : " stays on " + buttonNames[rest] + ".");
    }

    // Back to the default button of the action, swapping in the same way.
    function reset(target: string): void {
        const name = defaultOf(target);
        const before = buttons[name];
        const others = holders(target).filter(other => other !== name);
        const patch = { [name]: target };
        let given;
        others.forEach((other, index) => {
            const swaps = index === 0 && before !== target;
            if (swaps) given = other;
            patch[other] = swaps ? before : "";
        });
        change(target, patch, said(target, name, given, before));
    }

    function captured(name: string): void {
        if (action === "") return;
        if (page.prefs.fixedButtons.includes(name)) {
            tell(action, "The d-pad is fixed and cannot be changed. Press another button.", true);
            return;
        }
        const target = action;
        stop("");
        give(target, name);
    }

    readonly property Connections input: Connections {
        target: pane.controller
        function onCaptured(name: string): void {
            pane.captured(name);
        }
        function onMayActChanged(): void {
            if (pane.action === "") return;
            if (pane.controller.mayAct) lost.stop();
            else lost.restart();
        }
    }

    readonly property Connections pads: Connections {
        target: pane.page.session
        function onPadCountChanged(): void {
            if (pane.page.session.padCount === 0) pane.stop("Stopped: the gamepad is gone.");
        }
    }

    readonly property Connections saving: Connections {
        target: pane.page.prefs
        function onFailed(keys: var, message: string): void {
            if (keys.includes("buttons") && pane.told !== "") pane.tell(pane.told, "Not saved. Nothing changed.", true);
        }
    }

    readonly property Timer timeout: Timer {
        interval: pane.limit
        onTriggered: pane.stop("No button was pressed. Nothing changed.")
    }

    // The keyboard goes for a moment when a click makes the key surface anew.
    readonly property Timer lost: Timer {
        interval: 500
        onTriggered: pane.stop("Stopped: GameSnack lost the keyboard.")
    }

    function row(id: string): var {
        const writable = page.prefs.writable;
        if (id === "note:intro")
            return { kind: "note", text: "Choose an action, then press the button you want for it. The d-pad "
                + "and left stick always move and cannot be changed." };
        if (id === "all") {
            const any = actions.some(action => changed(action))
                || Object.keys(buttonNames).some(name => buttons[name] !== page.prefs.buttonDefaults[name]);
            return { kind: "button", label: "Reset all buttons", action: "Reset", enabled: writable && any,
                detail: told === "all" ? message : "",
                activate: () => {
                    page.restore("buttons");
                    tell("all", "All buttons are back to their defaults.", false);
                } };
        }
        const target = id.slice(7);
        if (!actions.includes(target)) return null;
        const mine = action === target;
        const found = holders(target).map(name => buttonNames[name]).join(", ");
        return {
            kind: "button", label: names[target], mark: mine ? "Press a button…" : found || "None", lit: mine,
            action: mine ? "Cancel" : "Change", enabled: writable,
            detail: told === target ? message
                : target === "nav" ? "Turns on GameSnack's keyboard and pad control." : "",
            warning: told === target && bad,
            activate: () => {
                if (mine) cancel();
                else capture(target);
            },
            reset: changed(target) && !mine ? () => reset(target) : undefined
        };
    }
}
