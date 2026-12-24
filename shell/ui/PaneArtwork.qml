import QtQuick

Pane {
    id: pane

    key: "artwork"
    title: "Online pictures"
    ids: ["onlineArtwork", "key"].concat(page.prefs.hasArtworkKey ? ["remove"] : [], ["note:privacy"])

    readonly property Pane entry: PaneKey { page: pane.page }

    function row(id: string): var {
        const prefs = page.prefs;
        const hasKey = prefs.hasArtworkKey;
        switch (id) {
        case "onlineArtwork": {
            const on = page.value("onlineArtwork");
            return {
                kind: "switch", label: "Download missing pictures", on: on, enabled: prefs.writable,
                detail: hasKey ? "From SteamGridDB."
                    : "From SteamGridDB. Does nothing until you add an API key below.",
                set: next => page.put("onlineArtwork", next),
                reset: on !== prefs.defaults.onlineArtwork ? () => page.restore("onlineArtwork") : undefined
            };
        }
        case "key":
            return {
                kind: "button", label: "SteamGridDB API key", mark: hasKey ? "Saved" : "None",
                action: hasKey ? "Replace" : "Add", enabled: prefs.writable,
                detail: (hasKey ? "It is not shown again." : "From your preferences on steamgriddb.com.")
                    + " Entering it needs a keyboard.",
                activate: () => page.open(entry)
            };
        case "remove":
            return {
                kind: "button", label: "Remove the key", action: "Remove", enabled: prefs.writable,
                activate: () => page.restore("steamGridDbKey")
            };
        case "note:privacy":
            return { kind: "note", text: (hasKey ? "" : "Nothing is sent without a key. ")
                + "While downloading is on, SteamGridDB receives your key and the Steam app ID or title of "
                + "each game that lacks pictures. Hidden games are left out. Like any website, it sees your IP "
                + "address." };
        }
        return null;
    }
}
