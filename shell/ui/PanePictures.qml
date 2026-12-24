import QtQuick
import Quickshell
import "Typed.js" as Typed

// The pictures set by hand for a game of a launcher.
Pane {
    id: pane

    // {id, title}
    property var game: null
    property var problem: ({})
    // Save leaves the page when it has worked; clearing does not.
    property bool saving: false

    readonly property var own: page.own
    readonly property var pictureKinds: ["cover", "hero", "logo"]
    readonly property var names: ({ cover: "Cover", hero: "Large picture", logo: "Logo" })
    readonly property string draftKey: "art:" + (game?.id ?? "")
    readonly property var saved: {
        const set = own.art[game?.id ?? ""] ?? {};
        return { cover: set.cover ?? "", hero: set.hero ?? "", logo: set.logo ?? "" };
    }

    key: "pictures"
    title: "Pictures"
    start: page.session.padActive ? "cancel" : "cover"
    ids: {
        const found = ["note:intro"];
        for (const kind of pictureKinds) {
            found.push(kind);
            if (saved[kind] !== "") found.push("clear:" + kind);
        }
        if (problem[""] !== undefined) found.push("note:problem");
        return found.concat(["save", "cancel"]);
    }

    function opened(): void {
        problem = {};
    }

    function closed(): void {
        if (own.drafted(draftKey)) page.say("Your changes are kept, not saved yet.", false, false);
    }

    function value(kind: string): string {
        return own.draft(draftKey, kind) ?? saved[kind];
    }

    function store(kind: string, text: string): void {
        if (text === value(kind)) return;
        own.keep(draftKey, kind, text === saved[kind] ? null : text);
        problem = {};
    }

    function clear(kind: string): void {
        if (own.busy) return;
        own.keep(draftKey, kind, null);
        problem = {};
        saving = false;
        page.expect(own.run([["art", game.id, kind, "--clear"]], ""), pane, "Cleared");
    }

    function refuse(problems: var): void {
        problem = problems;
        page.say("Not saved", true, true);
        page.select(pictureKinds.find(kind => problems[kind] !== undefined) ?? "save", true);
    }

    function save(): void {
        if (own.busy) return;
        const home = Quickshell.env("HOME");
        const problems = {};
        const steps = [];
        for (const kind of pictureKinds) {
            if (value(kind) === saved[kind]) continue;
            const found = Typed.picture(value(kind), home);
            if (found.error !== undefined) problems[kind] = found.error;
            else if (found.path !== saved[kind])
                steps.push(["art", game.id, kind, found.path === "" ? "--clear" : found.path]);
        }
        if (Object.keys(problems).length > 0) {
            refuse(problems);
        } else if (steps.length === 0) {
            own.discard(draftKey);
            page.home("pictures");
        } else {
            problem = {};
            saving = true;
            page.expect(own.run(steps, draftKey), pane, "Saved");
        }
    }

    function done(reply: var): void {
        if (saving) page.home("pictures");
    }

    function broke(message: string): void {
        const home = Quickshell.env("HOME");
        const kind = pictureKinds.find(kind => {
            const found = value(kind) === saved[kind] ? {} : Typed.picture(value(kind), home);
            return found.path && message.includes(page.short(found.path));
        });
        refuse({ [kind ?? ""]: message });
    }

    function row(id: string): var {
        switch (id) {
        case "note:intro":
            return { kind: "note", strong: true, text: "For “" + (game?.title ?? "") + "”. A picture set here "
                + "takes the place of its own: give the path of a PNG, JPEG or WebP file, up to 30 MiB. A "
                + "gamepad cannot enter text, but it can clear a picture." };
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
        }
        if (id.startsWith("clear:")) {
            const kind = id.slice(6);
            return { kind: "button", label: "Use its own " + names[kind].toLowerCase() + " again",
                detail: "Or a downloaded one.", action: "Clear", enabled: !own.busy, activate: () => clear(kind) };
        }
        if (names[id] === undefined) return null;
        return {
            kind: "field", label: names[id], value: value(id), placeholder: "Path of a picture",
            detail: problem[id] ?? (saved[id] !== "" ? "Set by hand." : "Not set by hand."),
            warning: problem[id] !== undefined, mark: saved[id] !== "" ? "Set" : "", elideMiddle: true,
            store: text => store(id, text), activate: () => save()
        };
    }
}
