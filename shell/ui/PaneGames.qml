import QtQuick
import "Typed.js" as Typed

// The user's own games, and the way to the pictures of the game which was
// selected on the shelf.
Pane {
    id: pane

    key: "games"
    title: "Your games"

    readonly property var own: page.own
    // A game of a launcher, whose pictures can be set here.
    readonly property var other: page.shelfGame !== null && page.shelfGame.source !== "manual" ? page.shelfGame : null
    readonly property Pane form: PaneGame { page: pane.page }
    readonly property Pane pictures: PanePictures { page: pane.page }

    ids: ["add"].concat(other !== null ? ["pictures"] : [],
        page.caveat !== "" ? ["note:notice"] : [],
        own.problem !== "" ? ["note:problem"] : [],
        own.games.length > 0 ? own.games.map(game => "game:" + game.id)
            : own.problem === "" ? ["note:empty"] : [],
        other === null ? ["note:pictures"] : [])

    function edit(id: string): void {
        form.gameId = id;
        page.open(form);
    }

    function row(id: string): var {
        switch (id) {
        case "add":
            return { kind: "button", label: "Add a game", detail: "A program, or an installed app.", action: "",
                mark: own.drafted("new") ? "Not saved" : "", activate: () => edit("") };
        case "pictures":
            if (other === null) return null;
            return { kind: "button", label: "Pictures for " + other.title, name: true,
                detail: "The game selected on the shelf.", action: "Change",
                mark: own.drafted("art:" + other.id) ? "Not saved" : "",
                activate: () => {
                    pictures.game = other;
                    page.open(pictures);
                } };
        case "note:notice":
            return { kind: "note", warning: true, text: page.caveat };
        case "note:problem":
            return { kind: "note", warning: true, text: page.short(own.problem) };
        case "note:empty":
            return { kind: "note", text: own.loaded ? "No games of your own yet." : "Reading your games…" };
        case "note:pictures":
            return { kind: "note", text: "To set pictures for a game from a launcher, select it on the shelf, "
                + "then open Settings." };
        }
        const game = own.games.find(game => "game:" + game.id === id);
        if (game === undefined) return null;
        return {
            kind: "button", label: game.title, name: true, detail: Typed.quote(game.command).replace(/\s+/g, " "),
            elide: true, mark: own.drafted(game.id) ? "Not saved" : "", action: "Edit", activate: () => edit(game.id)
        };
    }
}
