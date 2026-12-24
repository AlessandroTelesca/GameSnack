import QtQuick
import "Pads.js" as Pads

Pane {
    key: "behaviour"
    title: "Behaviour"
    ids: ["autoNavigation"]

    function row(id: string): var {
        const prefs = page.prefs;
        const on = page.value("autoNavigation");
        const pad = [Pads.button(prefs.buttons, "nav"), Pads.button(prefs.buttons, "settings")]
            .filter(name => name !== "").join(" or ");
        return {
            kind: "switch", label: "Ready on an empty desktop", on: on,
            detail: "While this monitor shows no window, the arrow keys, Enter and the gamepad work right away. "
                + "When off, call GameSnack with your shortcut, or press " + pad + " on a gamepad.",
            enabled: prefs.writable,
            set: next => page.put("autoNavigation", next),
            reset: on !== prefs.defaults.autoNavigation ? () => page.restore("autoNavigation") : undefined
        };
    }
}
