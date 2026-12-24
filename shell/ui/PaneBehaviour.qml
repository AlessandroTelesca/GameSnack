import QtQuick
import "Pads.js" as Pads

Pane {
    key: "behaviour"
    title: "Behavior"
    ids: ["autoNavigation"]

    function row(id: string): var {
        const prefs = page.prefs;
        const on = page.value("autoNavigation");
        const pad = [Pads.button(prefs.buttons, "nav"), Pads.button(prefs.buttons, "settings")]
            .filter(name => name !== "").join(" or ");
        return {
            kind: "switch", label: "Controls work on an empty desktop", on: on,
            detail: "With no window on this monitor, the arrow keys, Enter and the gamepad work at once. "
                + "When off, use your shortcut first, or " + pad + " on a gamepad.",
            enabled: prefs.writable,
            set: next => page.put("autoNavigation", next),
            reset: on !== prefs.defaults.autoNavigation ? () => page.restore("autoNavigation") : undefined
        };
    }
}
