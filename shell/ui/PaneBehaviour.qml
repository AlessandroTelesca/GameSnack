import QtQuick
import Quickshell
import "Pads.js" as Pads

// Automatic navigation, and the hotkeys: choose an action, then press the keys
// which are to do it everywhere.
Pane {
    id: pane

    key: "behaviour"
    title: "Behavior"

    readonly property var hotkeys: page.hotkeys
    readonly property var info: hotkeys.info
    readonly property var actions: ["toggle", "show", "hide", "nav", "settings"]
    readonly property var names: ({ toggle: "Show or hide GameSnack", show: "Show GameSnack",
        hide: "Hide GameSnack", nav: "Keyboard navigation", settings: "Open the settings" })
    // The variable is for the tests.
    readonly property int limit: Number(Quickshell.env("GAMESNACK_CAPTURE_MS")) || 10000

    // The action which waits for its keys, "" if none does.
    property string action
    // The run which is awaited: {token, about, command, own}, or null; "own"
    // for a set which leaves the line to the user.
    property var awaited: null
    // What there is to say, below the row of which action.
    property string told
    property string message
    property bool bad

    readonly property Pane include: PaneInclude { page: pane.page }
    readonly property Pane manual: PaneManual {
        page: pane.page
        behaviour: pane
    }
    // Of the file which the config is to load.
    readonly property string file: info?.file.split("/").pop() ?? ""
    // Our file is there and the config does not load it.
    readonly property string unloaded: "Set, but your config does not load " + file + " yet."

    // Mango takes the keys when it reads its config again, as it does after a
    // hotkey is set or removed. Running for as long as that may take.
    readonly property Timer reread: Timer { interval: 1000 }

    waiting: action !== ""
    waitsForKey: true

    // What was said is over once the section is left.
    readonly property bool inSight: page.pane === pane
    onInSightChanged: if (!inSight && page.sub !== include && page.sub !== manual) told = ""

    ids: ["autoNavigation", "note:hotkeys"].concat(
        info === null ? ["note:reading"]
        : !info.supported ? ["note:unsupported"].concat(actions.map(action => "note:command:" + action))
        : (info.problem !== "" ? ["note:problem"] : []).concat(info.manual ? ["manual"] : [],
            actions.map(action => "hotkey:" + action), ["note:keys"]))

    function tell(about: string, text: string, isBad: bool): void {
        told = about;
        message = text;
        bad = isBad;
    }

    function capture(next: string): void {
        action = next;
        tell(next, "Press the keys together. Esc cancels. If nothing happens, the combination is taken.", false);
        page.session.keyWanted = true;
        timeout.restart();
    }

    function cancel(): void {
        stop("");
    }

    // Ends the wait. why: "" when the user moves on.
    function stop(why: string): void {
        if (action === "") return;
        const about = action;
        action = "";
        page.session.keyWanted = false;
        timeout.stop();
        tell(why === "" ? "" : about, why, true);
    }

    function ask(about: string, command: string, input: var): void {
        awaited = { token: hotkeys.run(command, input), about: about, command: command,
            own: input?.manual === true };
    }

    function set(about: string, combination: string, allowed: bool, own: bool): void {
        ask(about, "set", { action: about, key: combination, include: allowed, manual: own });
    }

    function remove(about: string): void {
        tell("", "", false);
        ask(about, "remove", { action: about });
    }

    readonly property Connections keys: Connections {
        target: pane.page.session
        function onKeyTaken(key: int, scan: int, mods: int): void {
            if (pane.action === "") return;
            const about = pane.action;
            pane.stop("");
            pane.ask(about, "check", { action: about, press: { key: key, scan: scan, mods: mods } });
        }
        function onNavActiveChanged(): void {
            const session = pane.page.session;
            if (session.navActive) return;
            pane.stop("Stopped: GameSnack lost the keyboard.");
            if (!pane.reread.running) return;
            pane.reread.stop();
            Qt.callLater(() => {
                if (session.settingsOpen) session.startNav();
            });
        }
    }

    readonly property Connections replies: Connections {
        target: pane.hotkeys
        function onFinished(token: int, reply: var): void {
            const run = pane.awaited;
            if (run === null || run.token !== token) return;
            pane.awaited = null;
            if (reply.ok && run.command !== "check" && pane.info?.compositor === "mango"
                    && pane.page.session.navActive) pane.reread.restart();
            const instructed = pane.page.pane === pane.manual;
            if (!reply.ok) {
                pane.tell(run.about, pane.page.short(reply.error.message), true);
                if (instructed) pane.manual.problem = pane.message;
            } else if (run.command === "reload") {
                pane.manual.checked = true;
            } else if (run.command === "remove") {
                pane.tell(run.about, "Removed.", false);
            } else if (run.command === "set") {
                pane.tell(run.about, reply.manual ? pane.unloaded : "Set. It works from now on.", false);
                if (run.own && pane.page.pane === pane) pane.page.open(pane.manual);
                else if (instructed && !reply.manual) pane.page.close();
            } else if (!reply.needsInclude) {
                pane.set(run.about, reply.key, false, false);
            } else if (pane.page.pane === pane) {
                // The one time that the compositor's config is touched, and only if asked.
                pane.include.ask(reply, () => pane.set(run.about, reply.key, true, false),
                    () => pane.set(run.about, reply.key, false, true));
                pane.page.open(pane.include);
            }
        }
    }

    readonly property Timer timeout: Timer {
        interval: pane.limit
        onTriggered: pane.stop("No keys came. If nothing happened, the combination is taken.")
    }

    function row(id: string): var {
        const prefs = page.prefs;
        if (id === "autoNavigation") {
            const on = page.value("autoNavigation");
            const pad = [Pads.button(prefs.buttons, "nav"), Pads.button(prefs.buttons, "settings")]
                .filter(name => name !== "").join(" or ");
            return {
                kind: "switch", label: "Controls work on an empty desktop", on: on,
                detail: "With no window on this monitor, the arrow keys, Enter and the gamepad work at once. "
                    + "When off, use your shortcut first, or " + pad + " on a gamepad.",
                enabled: prefs.writable,
                set: next => page.put("autoNavigation", next),
                reset: on !== prefs.defaults.autoNavigation ? () => page.restore("autoNavigation") : undefined
            };
        }
        switch (id) {
        case "note:hotkeys":
            return { kind: "note", strong: true, text: "Hotkeys, which work everywhere" };
        case "note:reading":
            return { kind: "note", warning: hotkeys.problem !== "",
                text: hotkeys.problem !== "" ? page.short(hotkeys.problem) : "Reading your hotkeys…" };
        case "note:unsupported":
            return { kind: "note", text: "GameSnack cannot set them for this compositor. Bind these commands to "
                + "keys in its config:" };
        case "note:problem":
            return { kind: "note", warning: true, text: page.short(info?.problem ?? "") };
        case "manual": {
            const bound = manual.bound !== "";
            return {
                kind: "button", label: bound ? unloaded : "Your config does not load " + file + " yet.",
                action: "Instructions", warning: bound, detail: bound ? "The hotkeys work once it does." : "",
                activate: () => page.open(manual)
            };
        }
        case "note:keys":
            return { kind: "note", text: "Use Super, Ctrl or Alt with a key, or an F key. A combination which "
                + (info?.name ?? "the compositor")
                + " or another program has already never reaches GameSnack." };
        }
        if (id.startsWith("note:command:"))
            return { kind: "note", strong: true, text: (info?.command ?? "gamesnack") + " " + id.slice(13) };
        const target = id.slice(7);
        const bind = info?.binds?.[target];
        if (bind === undefined) return null;
        const mine = action === target;
        // Of a combination bound twice niri takes the later bind, Mango the earlier.
        const taken = bind.taken !== ""
            ? info.name + "'s config has this combination as well, and "
                + (bind.theirsWin ? "that wins: " : "this one wins over it: ") + bind.taken
            : "";
        return {
            kind: "button", label: names[target], mark: mine ? "Press the keys…" : bind.label || "None",
            lit: mine, action: mine ? "Cancel" : "Set", enabled: info.problem === "" && !hotkeys.busy,
            detail: told === target && message !== "" ? message : taken,
            warning: told === target ? bad : taken !== "",
            activate: () => {
                if (mine) cancel();
                else capture(target);
            },
            reset: bind.key !== "" && !mine ? () => remove(target) : undefined,
            resetLabel: "Remove", resetShown: true
        };
    }
}
