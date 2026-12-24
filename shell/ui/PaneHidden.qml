import QtQuick
import "Pads.js" as Pads

// The only way back for a hidden game once the message about it is gone.
Pane {
    key: "hidden"
    title: "Hidden games"
    note: page.session.hiddenGames.length > 0 ? String(page.session.hiddenGames.length) : ""
    ids: page.session.hiddenGames.length > 0 ? page.session.hiddenGames.map(game => "game:" + game.id)
        : ["note:empty"]

    function row(id: string): var {
        if (id === "note:empty") {
            const details = page.session.padActive ? Pads.button(page.prefs.buttons, "details") : "I";
            return { kind: "note", text: "No hidden games. To hide one, open its details"
                + (details === "" ? "" : " (" + details + ")") + " and choose Hide." };
        }
        const game = page.session.hiddenGames.find(game => "game:" + game.id === id);
        if (game === undefined) return null;
        return {
            kind: "button", label: game.title, name: true, detail: page.session.sourceName(game.source),
            action: "Show again", activate: () => page.session.setHidden(game.id, false)
        };
    }
}
