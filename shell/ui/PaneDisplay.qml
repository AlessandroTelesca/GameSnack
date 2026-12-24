import QtQuick

Pane {
    id: pane

    key: "display"
    title: "Display"
    ids: ["monitor", "cardSize", "backdrop", "animations"]

    readonly property Pane monitors: PaneMonitors { page: pane.page }

    function row(id: string): var {
        const prefs = page.prefs;
        switch (id) {
        case "monitor": {
            const current = prefs.outputs.find(output => output.name === prefs.output);
            const standard = prefs.defaults.output;
            return {
                kind: "button", label: "Monitor", mark: prefs.output, action: "Change",
                detail: current ? current.model : "Not connected", elide: true,
                enabled: prefs.writable,
                activate: () => page.open(monitors),
                reset: prefs.output !== standard && prefs.outputs.some(output => output.name === standard)
                    ? () => page.trial.start(standard) : undefined
            };
        }
        case "cardSize": {
            const value = page.value("cardSize");
            return {
                kind: "slider", label: "Cover size", value: value,
                from: prefs.ranges.cardSize[0], to: prefs.ranges.cardSize[1], step: 0.05,
                text: Math.round(value * 100) + " %", enabled: prefs.writable,
                set: size => page.put("cardSize", size),
                reset: value !== prefs.defaults.cardSize ? () => page.restore("cardSize") : undefined
            };
        }
        // The setting says how much the art covers; here it is what is left.
        case "backdrop": {
            const value = Math.round((1 - page.value("backdrop")) * 100) / 100;
            return {
                kind: "slider", label: "Wallpaper shows", value: value, from: 0, to: 1, step: 0.1,
                text: value === 0 ? "Behind the art" : value === 1 ? "All of it" : Math.round(value * 100) + " % through",
                detail: "How much of your wallpaper shows behind the game art.",
                enabled: prefs.writable,
                set: shows => page.put("backdrop", Math.round((1 - shows) * 100) / 100),
                reset: value !== 1 - prefs.defaults.backdrop ? () => page.restore("backdrop") : undefined
            };
        }
        case "animations": {
            const on = page.value("animations");
            return {
                kind: "switch", label: "Animations", on: on, enabled: prefs.writable,
                set: next => page.put("animations", next),
                reset: on !== prefs.defaults.animations ? () => page.restore("animations") : undefined
            };
        }
        }
        return null;
    }
}
