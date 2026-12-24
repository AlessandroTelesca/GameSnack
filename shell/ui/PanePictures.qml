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
    // The files kept. Their names say nothing, so the fields start empty, and an
    // empty field changes nothing.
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
        return own.draft(draftKey, kind) ?? "";
    }

    function store(kind: string, text: string): void {
        if (text === value(kind)) return;
        own.keep(draftKey, kind, text === "" ? null : text);
        problem = {};
    }

    function clear(kind: string): void {
        if (own.busy) return;
        own.keep(draftKey, kind, null);
        problem = {};
        saving = false;
        page.expect(own.run([["art", game.id, kind, "--clear"]], ""), pane, "Removed");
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
            const found = Typed.picture(value(kind), home);
            if (found.error !== undefined) problems[kind] = found.error;
            else if (found.path !== "" && found.path !== saved[kind]) steps.push(["art", game.id, kind, found.path]);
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
            const found = Typed.picture(value(kind), home);
            return found.path && message.includes(page.short(found.path));
        });
        refuse({ [kind ?? ""]: message });
    }

    function row(id: string): var {
        switch (id) {
        case "note:intro":
            return { kind: "note", strong: true, text: "Your own pictures for “" + (game?.title ?? "") + "”. "
                + "Enter the path of a PNG, JPEG or WebP file, up to 30 MiB. With a gamepad you can only remove "
                + "pictures." };
        case "note:problem":
            return { kind: "note", warning: true, text: problem[""] ?? "" };
        case "save":
            return { kind: "button", label: own.busy ? "Saving…" : "Save", action: "", enabled: !own.busy,
                activate: () => save() };
        case "cancel":
            return { kind: "button", label: own.drafted(draftKey) ? "Discard changes" : "Cancel", action: "",
                activate: () => {
                    own.discard(draftKey);
                    page.close();
                } };
        }
        if (id.startsWith("clear:")) {
            const kind = id.slice(6);
            return { kind: "button", label: "Remove your " + names[kind].toLowerCase(),
                detail: "The launcher's or a downloaded one is used again.", action: "Remove", enabled: !own.busy,
                activate: () => clear(kind) };
        }
        if (names[id] === undefined) return null;
        return {
            kind: "field", label: names[id], value: value(id),
            placeholder: saved[id] !== "" ? "Your picture is set" : "Path of a picture",
            detail: problem[id] ?? (saved[id] !== "" ? "Your picture. Enter another path to replace it."
                : "None of your own."),
            warning: problem[id] !== undefined, elideMiddle: true, store: text => store(id, text),
            activate: () => save()
        };
    }
}
