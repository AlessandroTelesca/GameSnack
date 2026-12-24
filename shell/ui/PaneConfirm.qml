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
            return { kind: "note", strong: true, text: "GameSnack is now on " + trial.to
                + ". Without an answer it goes back to " + trial.from + " in " + trial.remaining + " s." };
        case "back":
            return { kind: "button", label: "Go back to " + trial.from, action: "", activate: () => trial.revert() };
        case "keep":
            return { kind: "button", label: "Stay on " + trial.to, action: "", activate: () => trial.keep() };
        }
        return null;
    }
}
