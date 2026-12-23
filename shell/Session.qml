import QtQuick
import Quickshell

// What the user is doing, independent of any window.
Scope {
    id: root

    property bool navActive: false
    // Counts navigation sessions, so that a key surface on its way out cannot
    // end the next one.
    property int navRound: 0
    // Index into "entries" of the selected game, and its id, which is what stays
    // when the list changes.
    property int selected: 0
    property string selectedId: ""
    // The games on offer, in order. Filters over the library belong here.
    property var entries: []
    readonly property alias library: library
    // The id of the game being started, "" if none. See Launcher.
    readonly property alias launchingId: launcher.launchingId

    signal navStarted
    // goBack: nothing was done with the output, so the previous one can have the
    // focus again.
    signal navEnded(goBack: bool)
    // "entries", "selected" or both changed; emitted once they agree.
    signal changed

    function startNav(): void {
        if (navActive) return;
        navRound++;
        navActive = true;
        console.info("gamesnack: nav on");
        navStarted();
    }

    // reason: "escape", "command", "no focus", "focus lost", "activated" or
    // "output gone".
    function endNav(reason: string): void {
        if (!navActive) return;
        navActive = false;
        console.info("gamesnack: nav off: " + reason);
        navEnded(reason === "escape" || reason === "command" || reason === "no focus");
    }

    function select(index: int): void {
        const next = Math.max(0, Math.min(entries.length - 1, index));
        if (next === selected) return;
        selected = next;
        selectedId = entries[next]?.id ?? "";
        changed();
    }

    // Launching ends navigation mode, so that the window of the game gets the
    // keyboard. An entry without a command leaves everything as it is.
    function activate(index: int): void {
        if (entries.length === 0) return;
        select(index);
        console.info("gamesnack: activate " + selected);
        if (launcher.launch(entries[selected])) endNav("activated");
    }

    function windowOpened(): void {
        launcher.windowOpened();
    }

    // A new list: the selection stays on the same game, or goes to the closest
    // one in the old order that is still there.
    function show(list: var): void {
        const places = new Map(list.map((game, index) => [game.id, index]));
        let index = places.get(selectedId);
        for (let step = 1; index === undefined && step < entries.length; step++)
            index = places.get(entries[selected + step]?.id) ?? places.get(entries[selected - step]?.id);
        if (index === undefined) index = Math.max(0, Math.min(list.length - 1, selected));
        entries = list;
        selected = index;
        selectedId = list[index]?.id ?? "";
        changed();
    }

    Library {
        id: library
        onGamesChanged: root.show(games)
    }

    Launcher { id: launcher }
}
