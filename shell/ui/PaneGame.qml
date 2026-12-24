import QtQuick
import Quickshell
import "Typed.js" as Typed

// The form of one of the user's own games, new or saved. What is typed and not
// saved stays in OwnGames, however the form is left, until Save or Cancel.
Pane {
    id: pane

    // "" for a new one.
    property string gameId
    // What is wrong: {FIELD: message}, with "" for none of the fields.
    property var problem: ({})

    readonly property var own: page.own
    readonly property string draftKey: gameId === "" ? "new" : gameId
    readonly property var game: own.games.find(game => game.id === gameId) ?? null
    readonly property var saved: ({
        name: game?.title ?? "", command: game ? Typed.quote(game.command) : "", cover: game?.cover ?? "",
        hero: game?.hero ?? "", logo: game?.logo ?? ""
    })
    readonly property var pictureKinds: ["cover", "hero", "logo"]
    readonly property Pane apps: PaneApps { page: pane.page }
    readonly property Pane removal: PaneRemove { page: pane.page }

    key: "game"
    title: gameId === "" ? "Add a game" : "Edit game"
    start: !page.session.padActive ? "name" : gameId === "" ? "apps" : "cancel"
    ids: (gameId === "" ? ["apps"] : []).concat(["note:keyboard", "name", "command", "note:pictures"], pictureKinds,
        problem[""] !== undefined ? ["note:problem"] : [], ["save", "cancel"], gameId === "" ? [] : ["remove"])

    function opened(): void {
        problem = {};
    }

    function closed(): void {
        if (own.drafted(draftKey)) page.say("Your changes are kept, not saved yet.", false, false);
    }

    function value(field: string): string {
        return own.draft(draftKey, field) ?? saved[field];
    }

    function store(field: string, text: string): void {
        if (text === value(field)) return;
        own.keep(draftKey, field, text === saved[field] ? null : text);
        if (problem[field] === undefined && problem[""] === undefined) return;
        const next = Object.assign({}, problem);
        delete next[field];
        delete next[""];
        problem = next;
    }

    // Shows what is wrong, at the first of the fields it is about.
    function refuse(problems: var): void {
        problem = problems;
        const field = ["name", "command"].concat(pictureKinds).find(field => problems[field] !== undefined);
        page.say("Not saved", true, true);
        page.select(field ?? "save", true);
    }

    function save(): void {
        if (own.busy) return;
        const home = Quickshell.env("HOME");
        const adding = gameId === "";
        const problems = {};
        const options = [];
        let command = null;

        const name = value("name").replace(/\s*[\n\r]+\s*/g, " ").trim();
        if (name === "") problems.name = "Give the game a name.";
        else if (adding || value("name") !== saved.name) options.push("--title", name);

        // A command which was not touched stays as it is.
        if (adding || value("command") !== saved.command) {
            const split = Typed.split(value("command"), home);
            if (split.error !== undefined) problems.command = split.error;
            else if (split.args.length === 0 || split.args[0] === "")
                problems.command = "Enter the command which starts the game.";
            else command = split.args;
        }

        for (const kind of pictureKinds) {
            if (value(kind) === saved[kind]) continue;
            const found = Typed.picture(value(kind), home);
            if (found.error !== undefined) problems[kind] = found.error;
            else if (found.path !== saved[kind]) options.push("--" + kind, found.path);
        }

        if (Object.keys(problems).length > 0) {
            refuse(problems);
            return;
        }
        problem = {};
        if (!adding && options.length === 0 && command === null) {
            own.discard(draftKey);
            page.home("game:" + gameId);
            return;
        }
        const args = (adding ? ["add"] : ["edit", gameId]).concat(options,
            command === null ? [] : ["--"].concat(command));
        page.expect(own.run([args], draftKey), pane, adding ? "Added" : "Saved");
    }

    function done(reply: var): void {
        page.home("game:" + reply.game.id);
    }

    function broke(message: string): void {
        // A message which ends in the path of a picture is about that one.
        const home = Quickshell.env("HOME");
        const kind = pictureKinds.find(kind => {
            const found = value(kind) === saved[kind] ? {} : Typed.picture(value(kind), home);
            return found.path && message.includes(page.short(found.path));
        });
        refuse({ [kind ?? ""]: message });
    }

    function field(name: string, label: string, placeholder: string, help: string): var {
        return {
            kind: "field", label: label, value: value(name), placeholder: placeholder,
            detail: problem[name] ?? help, warning: problem[name] !== undefined,
            elideMiddle: pictureKinds.includes(name), store: text => store(name, text), activate: () => save()
        };
    }

    function row(id: string): var {
        switch (id) {
        case "apps":
            return { kind: "button", label: "Choose an installed app", detail: "Adds it at once.", action: "",
                enabled: !own.busy, activate: () => page.open(apps) };
        case "note:keyboard":
            return { kind: "note", text: gameId === ""
                ? "Or fill this in with a keyboard: a gamepad cannot enter text."
                : "A gamepad cannot enter text: use a keyboard to change these." };
        case "name":
            return field("name", "Name", "What the game is called", "");
        case "command":
            return field("command", "Command", "What starts it, such as mygame --fullscreen",
                "Quotes keep words with spaces together. Nothing else of a shell works: no pipes, no "
                + "$variables, no *.");
        case "note:pictures":
            return { kind: "note", text: "A picture is the path of a PNG, JPEG or WebP file, up to 30 MiB: "
                + "paste or type it. Empty means no picture." };
        case "cover":
            return field("cover", "Cover", "No picture", "The tall picture on the shelf.");
        case "hero":
            return field("hero", "Large picture", "No picture", "Behind the shelf while the game is selected.");
        case "logo":
            return field("logo", "Logo", "No picture", "Shown in place of the name.");
        case "note:problem":
            return { kind: "note", warning: true, text: problem[""] ?? "" };
        case "save":
            return { kind: "button", label: own.busy ? "Saving…" : "Save", action: "", enabled: !own.busy,
                activate: () => save() };
        case "cancel":
            return { kind: "button", label: "Cancel", action: "", activate: () => {
                own.discard(draftKey);
                page.close();
            } };
        case "remove":
            return { kind: "button", label: "Remove this game…", action: "", enabled: !own.busy,
                activate: () => {
                    removal.gameId = gameId;
                    page.open(removal);
                } };
        }
        return null;
    }
}
