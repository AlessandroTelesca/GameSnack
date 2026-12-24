import QtQuick

Pane {
    key: "launchers"
    title: "Launchers"
    ids: Object.keys(page.session.sourceNames).map(name => "source:" + name)

    function row(id: string): var {
        const name = id.slice(7);
        const on = page.sourceOn(name);
        const count = page.session.library.games.filter(game => game.source === name).length;
        return {
            kind: "switch", label: page.session.sourceName(name), on: on,
            detail: !on ? "Its games are not listed." : count === 0 ? "No games found" : count === 1 ? "1 game"
                : count + " games",
            enabled: page.prefs.writable,
            set: next => page.putSource(name, next),
            reset: !on ? () => page.putSource(name, true) : undefined
        };
    }
}
