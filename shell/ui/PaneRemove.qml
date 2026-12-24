import QtQuick

// Asks once before an own game is removed; keeping it has the focus.
Pane {
    id: pane

    property string gameId
    property string problem

    readonly property var own: page.own
    readonly property var game: own.games.find(game => game.id === gameId) ?? null
    // Where the focus goes in the list once it is gone.
    property string next

    key: "remove"
    title: "Remove this game?"
    start: "keep"
    ids: ["note:ask"].concat(problem !== "" ? ["note:problem"] : [], ["keep", "remove"])

    function opened(): void {
        problem = "";
    }

    function remove(): void {
        const at = own.games.findIndex(game => game.id === gameId);
        const other = own.games[at + 1] ?? own.games[at - 1];
        next = other ? "game:" + other.id : "add";
        problem = "";
        page.expect(own.run([["remove", gameId]], gameId), pane, "Removed");
    }

    function done(reply: var): void {
        page.home(next);
    }

    function broke(message: string): void {
        problem = message;
    }

    function row(id: string): var {
        switch (id) {
        case "note:ask":
            return { kind: "note", strong: true, text: "Only the entry in GameSnack is removed"
                + (game ? " (“" + game.title + "”)" : "") + ", with its pictures there. The game itself is not "
                + "touched." };
        case "note:problem":
            return { kind: "note", warning: true, text: problem };
        case "keep":
            return { kind: "button", label: "Keep it", action: "", activate: () => page.close() };
        case "remove":
            return { kind: "button", label: "Remove from GameSnack", action: "", enabled: !own.busy,
                activate: () => remove() };
        }
        return null;
    }
}
