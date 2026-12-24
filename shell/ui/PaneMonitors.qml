import QtQuick

// The monitors to choose from, and the configured one if it is not among them.
Pane {
    key: "monitors"
    title: "Monitor"
    start: "output:" + page.prefs.output
    ids: {
        const names = page.prefs.outputs.map(output => output.name);
        if (!names.includes(page.prefs.output)) names.push(page.prefs.output);
        return names.map(name => "output:" + name);
    }

    function row(id: string): var {
        const name = id.slice(7);
        const output = page.prefs.outputs.find(output => output.name === name);
        const current = name === page.prefs.output;
        return {
            kind: "button", label: name, name: true, detail: output ? output.model : "Not connected", elide: true,
            mark: current ? "Current" : "", action: "", enabled: page.prefs.writable && output !== undefined,
            activate: () => {
                page.close();
                if (!current) page.trial.start(name);
            }
        };
    }
}
