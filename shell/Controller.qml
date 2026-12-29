import QtQuick
import Quickshell
import Quickshell.Io
import "compositor"

// Gamepads, through gamesnack-pad (see the head of native/gamesnack-pad.c). It
// reads the pads during games as well, so it only runs while the desktop has the
// focus, and what it says is checked again line by line.
Scope {
    id: root

    required property Session session
    required property Adapter compositor
    // Whether the output is there to show anything on.
    required property bool shown
    // The key surface of this navigation session has the keyboard. The compositor
    // takes it away for a lock screen, a launcher and whatever else wants the keys.
    required property bool keyboard
    // Navigation mode turned itself on.
    required property bool automatic

    // Navigation mode is wanted, as by "gamesnack nav on", and with it the
    // settings page if so.
    signal navRequested(settings: bool)

    // What a button does, by the name of an action below. "" is nothing. The
    // defaults and what may be changed are in Settings.qml.
    required property var buttons

    // repeats: goes on while the button is held. inSearch: also while the search
    // field is open. wakes: outside navigation mode, asks for it. On the
    // settings page every button goes to the page, by way of Session.
    readonly property var actions: ({
        up: { repeats: true, inSearch: true, run: () => root.session.up() },
        down: { repeats: true, inSearch: true, run: () => root.session.down() },
        left: { repeats: true, inSearch: true, run: () => root.session.left() },
        right: { repeats: true, inSearch: true, run: () => root.session.right() },
        previousCategory: { run: () => root.session.nextCategory(-1) },
        nextCategory: { run: () => root.session.nextCategory(1) },
        accept: { inSearch: true, run: () => root.accept() },
        back: { inSearch: true, run: () => root.back() },
        details: { run: () => root.session.toggleDetails() },
        favorite: { run: () => root.session.favorite() },
        settings: { wakes: true, page: true, inSearch: true, run: () => root.settings() },
        nav: { wakes: true, inSearch: true, run: () => {} }
    })

    // The helper may run, and its lines are read.
    readonly property bool gate: shown && compositor.connected
        && (compositor.focusedWindowId === null || session.navActive) && session.launchingId === ""
    // A button may act. No focused window is not enough for that: there is none
    // on a lock screen either.
    readonly property bool mayAct: gate && session.navActive && keyboard && compositor.focusedWindowId === null
    // A button may ask for navigation mode. Without a window in sight, no focused
    // window means an empty desktop, not a surface that holds the keyboard.
    readonly property bool mayWake: gate && !session.navActive && compositor.focusedWindowId === null
        && compositor.isEmpty(compositor.focusedOutput)

    // The variables of the environment are for the tests, but for the path.
    readonly property string helper: Quickshell.env("GAMESNACK_PAD") || Quickshell.shellDir + "/../build/gamesnack-pad"
    readonly property int readyLimit: Number(Quickshell.env("GAMESNACK_PAD_READY_MS")) || 10000
    // A window that has just opened may not be known here yet. What starts a game
    // or takes the keyboard waits this long and looks again.
    readonly property int confirmDelay: Number(Quickshell.env("GAMESNACK_PAD_CONFIRM_MS")) || 100
    // The gate must have been open this long, so that windows opening and closing
    // in series start nothing.
    readonly property int settleDelay: 150

    readonly property bool running: child.running && !stopping
    // The helper is listening.
    property bool ready: false
    property bool stopping: false
    // There is no helper, so that is that.
    property bool unavailable: false
    readonly property bool wanted: gate && !unavailable

    // Set while the settings page waits for a button to give an action to. A
    // press then goes to it by name and does nothing else.
    property bool capturing: false
    signal captured(string name)

    // Keys whose press has acted, which may therefore repeat.
    property var held: new Set()
    // Keys which are down, and those which were so when the wait began: the press
    // that started it is not its answer.
    property var down: new Set()
    property var opening: new Set()
    // What waits for confirmDelay.
    property var pending: null

    property int failures: 0
    // How long after the last failure, and when that is over.
    property int backoff: 0
    property double notBefore: 0
    property bool outage: false
    property int status: -1
    // What has come without a line break, and the lines of the current second.
    property string rest: ""
    property double second: 0
    property int lines: 0
    // The helper has said how many pads there are.
    property bool counted: false
    // Button lines read, for the tests.
    property int seen: 0

    onWantedChanged: wanted ? plan() : stop()
    onGateChanged: if (!gate) cancel()
    // What is held was pressed for what it did before.
    onButtonsChanged: cancel()
    onMayActChanged: if (!mayAct) cancel()
    onCapturingChanged: {
        cancel();
        opening = new Set(down);
    }

    function cancel(): void {
        held = new Set();
        pending = null;
        confirm.stop();
    }

    function later(action: var): void {
        if (confirm.running) return;
        pending = action;
        confirm.restart();
    }

    function settings(): void {
        if (session.settingsOpen) session.closeSettings();
        else session.openSettings("");
    }

    function accept(): void {
        // Nothing is started there. Only keeps the results in the field.
        if (session.settingsOpen || session.searching) {
            session.accept();
            return;
        }
        const game = session.selectedId;
        const round = session.navRound;
        later(() => {
            if (root.mayAct && !root.session.searching && !root.session.settingsOpen
                    && root.session.navRound === round
                    && root.session.selectedId === game)
                root.session.accept();
        });
    }

    // In automatic mode there is nothing to go back to from the covers: leaving
    // would only make the pad dead until the mode is asked for again.
    function back(): void {
        if (session.settingsOpen || session.searching || session.detailsOpen || session.search !== ""
                || !automatic)
            session.back();
    }

    function press(key: string): void {
        if (capturing) {
            if (mayAct && !opening.has(key)) {
                session.padActive = true;
                captured(key);
            }
            return;
        }
        const action = actions[buttons[key]];
        if (action === undefined) return;
        if (!session.navActive) {
            // The button is used up by asking.
            if (action.wakes && mayWake)
                later(() => {
                    if (!root.mayWake) return;
                    root.session.padActive = true;
                    root.navRequested(action.page ?? false);
                });
            return;
        }
        if (!mayAct) return;
        session.padActive = true;
        if (session.searching && !session.settingsOpen && !action.inSearch) return;
        held.add(key);
        action.run();
    }

    function repeat(key: string): void {
        const action = actions[buttons[key]];
        if (capturing || !action?.repeats || !mayAct || !held.has(key)) return;
        session.padActive = true;
        action.run();
    }

    function pads(count: int): void {
        session.padCount = count;
        if (count === 0) session.padActive = false;
    }

    function read(line: string): void {
        let match = line.match(/^(press|repeat|release) (up|down|left|right|a|b|x|y|lb|rb|start|back|guide)$/);
        if (match) {
            seen++;
            if (!ready) return;
            if (match[1] === "press") {
                press(match[2]);
                down.add(match[2]);
            } else if (match[1] === "repeat") {
                repeat(match[2]);
            } else {
                held.delete(match[2]);
                down.delete(match[2]);
                opening.delete(match[2]);
            }
            return;
        }
        match = line.match(/^(connected|disconnected) ([0-9]{1,3})$/);
        if (match) {
            counted = true;
            pads(Number(match[2]));
        } else if (line === "ready") {
            // Without a pad there is no line about one.
            if (!counted) pads(0);
            ready = true;
            hung.stop();
            healthy.restart();
        }
    }

    // Lines are split here, so that output without a line break stays bounded.
    function feed(data: string): void {
        if (!gate || stopping) return;
        const now = Date.now();
        // Also when the clock was set back.
        if (Math.abs(now - second) >= 1000) {
            second = now;
            lines = 0;
        }
        const parts = (rest + data).split("\n");
        rest = parts.pop();
        lines += parts.length;
        if (lines > 200 || rest.length > 200) {
            failed("says too much");
            stopping = true;
            rest = "";
            child.signal(9);
            return;
        }
        // The gate may close on the way.
        for (const line of parts) {
            if (!gate || stopping) return;
            read(line);
        }
    }

    function plan(): void {
        if (!wanted || child.running) return;
        // Never longer than the backoff, should the clock have been set back.
        start.interval = Math.max(settleDelay, Math.min(backoff, notBefore - Date.now()));
        start.restart();
    }

    function stop(): void {
        start.stop();
        hung.stop();
        healthy.stop();
        cancel();
        down = new Set();
        ready = false;
        if (!child.running || stopping) return;
        stopping = true;
        child.running = false;
        killer.restart();
    }

    function failed(what: string): void {
        failures++;
        backoff = [1000, 2000, 5000, 30000][Math.min(failures - 1, 3)];
        notBefore = Date.now() + backoff;
        hung.stop();
        healthy.stop();
        cancel();
        down = new Set();
        ready = false;
        pads(0);
        if (!outage) console.warn("gamesnack: controller: gamesnack-pad " + what + ", starting it again");
        outage = true;
    }

    function ended(): void {
        killer.stop();
        const meant = stopping;
        stopping = false;
        rest = "";
        // As the shell and as setpriv say that a program cannot be run.
        if (!meant && (status === 126 || status === 127)) {
            unavailable = true;
            stop();
            pads(0);
            console.info("gamesnack: no controller support: cannot run " + helper + " (exit status " + status + ")");
            return;
        }
        if (!meant) failed("ended (status " + status + ")");
        plan();
    }

    // However the page goes, nothing waits for a button without it.
    Connections {
        target: root.session
        function onSettingsOpenChanged(): void {
            if (!root.session.settingsOpen) root.capturing = false;
        }
    }

    Component.onCompleted: plan()

    Process {
        id: child
        // pdeathsig: the child holds the lock of "gamesnack run", so it must not
        // outlive the shell.
        command: ["setpriv", "--pdeathsig", "TERM", "--", root.helper]
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => root.feed(data)
        }
        onExited: (exitCode, exitStatus) => root.status = exitStatus === 0 ? exitCode : -1
        // Not "exited", which is not sent when the start itself fails.
        onRunningChanged: if (!running) root.ended()
    }

    Timer {
        id: start
        onTriggered: {
            if (!root.wanted || child.running) return;
            root.status = -1;
            root.rest = "";
            root.lines = 0;
            root.counted = false;
            child.running = true;
            hung.restart();
        }
    }

    // A helper that never listens.
    Timer {
        id: hung
        interval: root.readyLimit
        onTriggered: {
            root.failed("did not get ready");
            root.stopping = true;
            child.signal(9);
        }
    }

    // For a helper that ignores being asked to end.
    Timer {
        id: killer
        interval: 2000
        onTriggered: child.signal(9)
    }

    // It has been listening for a while: the next failure is a new one.
    Timer {
        id: healthy
        interval: 30000
        onTriggered: {
            root.failures = 0;
            root.outage = false;
        }
    }

    Timer {
        id: confirm
        interval: root.confirmDelay
        onTriggered: {
            const action = root.pending;
            root.pending = null;
            if (action) action();
        }
    }
}
