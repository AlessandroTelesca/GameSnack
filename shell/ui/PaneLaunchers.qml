import QtQuick

Pane {
    key: "launchers"
    title: "Launchers"
    ids: Object.keys(page.session.sourceNames).map(name => "source:" + name)

    function row(id: string): var {
        const name = id.slice(7);
        const on = page.sourceOn(name);
        const found = page.session.library.games.filter(game => game.source === name);
        // As in the bar of categories, which leaves the hidden ones out.
        const hidden = found.filter(game => page.session.isHidden(game.id)).length;
        const shown = found.length - hidden;
        const counts = [shown === 1 ? "1 game" : shown > 0 ? shown + " games" : "",
            hidden > 0 ? hidden + " hidden" : ""].filter(text => text !== "").join(", ");
        return {
            kind: "switch", label: page.session.sourceName(name), on: on,
            detail: !on ? "Its games are not listed." : counts || "No games found",
            enabled: page.prefs.writable,
            set: next => page.putSource(name, next),
            reset: !on ? () => page.putSource(name, true) : undefined
        };
    }
}
