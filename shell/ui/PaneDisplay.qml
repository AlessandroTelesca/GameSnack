import QtQuick

Pane {
    id: pane

    key: "display"
    title: "Display"
    ids: ["monitor", "design", "cardSize", "backdrop", "animations"]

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
        case "design": {
            const value = page.value("design");
            return {
                kind: "choice", label: "Design", value: value,
                options: [{ value: "dms", label: "DMS" }, { value: "classic", label: "Classic" },
                          { value: "modern", label: "Modern" }],
                detail: "DMS: as DankMaterialShell. Modern: wide cards, glass and light.",
                enabled: prefs.writable,
                set: design => page.put("design", design),
                reset: value !== prefs.defaults.design ? () => page.restore("design") : undefined
            };
        }
        case "cardSize": {
            const value = page.value("cardSize");
            return {
                kind: "slider", label: "Cover size", value: value,
                from: prefs.ranges.cardSize[0], to: prefs.ranges.cardSize[1], step: 0.05,
                text: Math.round(value * 100) + "%", enabled: prefs.writable,
                set: size => page.put("cardSize", size),
                reset: value !== prefs.defaults.cardSize ? () => page.restore("cardSize") : undefined
            };
        }
        // The setting says how much the pictures cover; here it is what is left.
        case "backdrop": {
            const value = Math.round((1 - page.value("backdrop")) * 100) / 100;
            return {
                kind: "slider", label: "Wallpaper through the pictures", value: value, from: 0, to: 1, step: 0.1,
                text: Math.round(value * 100) + "%",
                detail: "0%: only the game's picture. 100%: only your wallpaper.",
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
