import QtQuick
import Quickshell

// The installed apps, to add one as a game.
Pane {
    id: pane

    key: "apps"
    title: "Installed apps"

    property string filter
    property string problem

    // Those which menus show, by name. A later entry with an id hides no
    // earlier one.
    readonly property var apps: {
        const found = new Map();
        for (const app of DesktopEntries.applications.values)
            if (!app.noDisplay && !found.has(app.id)) found.set(app.id, app);
        return Array.from(found.values()).sort((a, b) => a.name.localeCompare(b.name) || a.id.localeCompare(b.id));
    }
    readonly property var byId: new Map(apps.map(app => [app.id, app]))
    readonly property var shown: {
        const words = page.session.fold(filter).split(/\s+/).filter(word => word !== "");
        return apps.filter(app => {
            const text = page.session.fold(app.name + " " + app.genericName);
            return words.every(word => text.includes(word));
        });
    }

    ids: ["filter"].concat(problem !== "" ? ["note:problem"] : [],
        shown.length > 0 ? shown.map(app => "app:" + app.id) : ["note:none"])
    start: page.session.padActive && shown.length > 0 ? "app:" + shown[0].id : "filter"

    function opened(): void {
        filter = "";
        problem = "";
    }

    function add(id: string): void {
        problem = "";
        // With ".desktop", or an id which ends in it could find another entry.
        page.expect(page.own.run([["add", "--desktop", id + ".desktop"]], ""), pane, "Added");
    }

    function done(reply: var): void {
        page.home("game:" + reply.game.id);
    }

    function broke(message: string): void {
        problem = message;
    }

    function row(id: string): var {
        if (id === "filter")
            return { kind: "field", value: filter, placeholder: "Type to search", verb: "Go to results",
                store: text => filter = text,
                activate: () => {
                    if (shown.length > 0) page.select("app:" + shown[0].id, true);
                } };
        if (id === "note:problem") return { kind: "note", warning: true, text: problem };
        if (id === "note:none")
            return { kind: "note", text: apps.length > 0 ? "No app has that name." : "No installed apps were found." };
        const app = byId.get(id.slice(4));
        if (app === undefined) return null;
        const about = app.genericName || app.comment;
        return { kind: "button", label: app.name, name: true, detail: about.replace(/\s+/g, " "), elide: true,
            action: "Add", enabled: !page.own.busy, activate: () => add(app.id) };
    }
}
