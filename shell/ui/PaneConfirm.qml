import QtQuick

// After another monitor has been chosen (see MonitorTrial). "Go back" has the
// focus, so that pressing twice on the old monitor does not keep the new one.
Pane {
    key: "confirm"
    title: "Keep this monitor?"
    ids: ["note:ask", "back", "keep"]
    start: "back"

    function row(id: string): var {
        const trial = page.trial;
        switch (id) {
        case "note:ask":
            return { kind: "note", text: "GameSnack moves to " + trial.to + ". It goes back to " + trial.from
                + " in " + trial.remaining + " s unless you keep it." };
        case "back":
            return { kind: "button", label: "Go back", action: "", activate: () => trial.revert() };
        case "keep":
            return { kind: "button", label: "Keep it on " + trial.to, action: "", activate: () => trial.keep() };
        }
        return null;
    }
}
