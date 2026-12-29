import QtQuick

Pane {
    id: pane

    key: "display"
    title: "Display"
    ids: ["monitor", "design", "light", "cardSize", "selectedSize", "outline",
          "cardPosition", "backdrop", "animations"]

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
        case "light": {
            const value = page.value("light");
            // What happens round the selected card, in "modern" alone.
            const modern = page.value("design") === "modern";
            const does = { circle: "Round the selected card, once.", glow: "A glow round the selected card, once.",
                           still: "Nothing moves. The selected card glows still." };
            return {
                kind: "choice", label: "Light", value: value,
                options: [{ value: "circle", label: "Circle" }, { value: "glow", label: "Glow" },
                          { value: "still", label: "Still" }],
                detail: modern ? does[value] : "Only in the design Modern.",
                enabled: prefs.writable && modern,
                set: light => page.put("light", light),
                reset: value !== prefs.defaults.light ? () => page.restore("light") : undefined
            };
        }
        case "cardSize": {
            const value = page.value("cardSize");
            return {
                kind: "slider", label: "Size of the other covers", value: value,
                from: prefs.ranges.cardSize[0], to: prefs.ranges.cardSize[1], step: 0.05,
                text: Math.round(value * 100) + "%", enabled: prefs.writable,
                set: size => page.put("cardSize", size),
                reset: value !== prefs.defaults.cardSize ? () => page.restore("cardSize") : undefined
            };
        }
        case "selectedSize": {
            const value = page.value("selectedSize");
            return {
                kind: "slider", label: "Size of the selected cover", value: value,
                from: prefs.ranges.selectedSize[0], to: prefs.ranges.selectedSize[1], step: 0.05,
                text: Math.round(value * 100) + "%", enabled: prefs.writable,
                detail: page.sizeSet() ? "" : "As the other covers.",
                set: size => page.put("selectedSize", size),
                reset: page.sizeSet() ? () => page.restore("selectedSize") : undefined
            };
        }
        case "outline": {
            const value = page.value("outline");
            return {
                kind: "slider", label: "Outline of the selected cover", value: value,
                from: prefs.ranges.outline[0], to: prefs.ranges.outline[1], step: 0.1,
                text: value === 0 ? "None" : Math.round(value * 100) + "%", enabled: prefs.writable,
                set: outline => page.put("outline", outline),
                reset: value !== prefs.defaults.outline ? () => page.restore("outline") : undefined
            };
        }
        case "cardPosition": {
            const value = page.value("cardPosition");
            return {
                kind: "choice", label: "Position of the cards", value: value,
                options: [{ value: "top", label: "Top" }, { value: "bottom", label: "Bottom" }],
                detail: "At the top the categories are above the covers, the rest below.",
                enabled: prefs.writable,
                set: position => page.put("cardPosition", position),
                reset: value !== prefs.defaults.cardPosition ? () => page.restore("cardPosition") : undefined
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
