import QtQuick
import Quickshell
import Quickshell.Io
import "compositor"

// For a compositor which does not give the keyboard back to automatic mode's
// key surface (Adapter.keysComeBack): maps that surface anew, which is what
// gets it the keys, once whatever took them has gone.
//
// A newly mapped surface takes the keys from another which is merely on-demand,
// such as a launcher may be. So not while a layer surface is there above the
// bottom layer which was not while the keys were here. An exclusive one and a
// lock screen keep the keys by themselves: then nothing happens, and it is
// tried again when the compositor next says something.
Scope {
    id: root

    required property Adapter compositor
    // The key surface (KeyGrabber.qml), null if there is none.
    required property var grabber
    // Automatic mode is on, and the desktop is still the focused, empty one.
    required property bool wanted

    readonly property bool held: grabber !== null && grabber.focused
    readonly property bool lost: wanted && grabber !== null && !grabber.focused

    // The layer surfaces there were while the keys were here, null if unknown.
    property var baseline: null
    // What the running query is for: "baseline", "check" or none.
    property string asked: ""
    property bool again: false
    // Until then, a switch of the tag is being followed: the keys are wanted
    // back whatever is above.
    property double switchedUntil: 0
    // When the keys last came, and when of late they were gone again at once, as
    // when something takes them every time.
    property double heldSince: 0
    property var bounces: []
    property int polls: 0
    property bool gaveUp: false
    // There has been a switch of the tag since the keys last came.
    property bool stale: false

    onGrabberChanged: {
        baseline = null;
        heldSince = 0;
        bounces = [];
        gaveUp = false;
    }
    onHeldChanged: {
        if (!held) {
            const now = Date.now();
            if (Math.abs(now - heldSince) < 250) bounces = bounces.concat([now]);
            return;
        }
        heldSince = Date.now();
        stale = false;
        delay.stop();
        polls = 0;
        switchedUntil = 0;
        ask("baseline");
    }
    onLostChanged: {
        if (lost) later(150);
        else delay.stop();
    }

    function later(wait: int): void {
        delay.interval = wait;
        delay.restart();
    }

    function ask(purpose: string): void {
        if (asked !== "") {
            again = true;
            return;
        }
        asked = purpose;
        query.command = ["env", ...compositor.layersCommand()];
        query.running = true;
        watchdog.restart();
    }

    // How many of the surfaces of "now" were not there before.
    function newer(now: var): int {
        if (baseline === null) return 0;
        const before = baseline.slice();
        let count = 0;
        for (const surface of now) {
            const at = before.indexOf(surface);
            if (at < 0) count++;
            else before.splice(at, 1);
        }
        return count;
    }

    function answered(ok: bool, text: string): void {
        const purpose = asked;
        asked = "";
        watchdog.stop();
        let layers = null;
        try {
            if (ok) layers = compositor.parseLayers(text);
        } catch (error) {}
        if (purpose === "baseline") {
            if (held) baseline = layers;
        } else if (lost) {
            if (layers !== null && newer(layers) > 0 && Date.now() >= switchedUntil) {
                // Until they are gone, less often after a while.
                polls++;
                later(polls < 40 ? 250 : 1000);
            } else {
                regain();
            }
        }
        if (!again) return;
        again = false;
        if (held) ask("baseline");
        else if (lost) later(150);
    }

    // Never over and over, should something take the keys each time.
    function regain(): void {
        const now = Date.now();
        bounces = bounces.filter(at => Math.abs(now - at) < 5000);
        if (bounces.length >= 4) {
            if (!gaveUp) console.info("gamesnack: nav: the keyboard is taken again and again, waiting");
            gaveUp = true;
            later(5000);
            return;
        }
        grabber.remap();
    }

    Connections {
        target: root.compositor

        function onFocusMayHaveMoved(): void {
            if (root.lost && !delay.running) root.later(150);
        }

        // Mango takes the keys from a layer surface on such a switch. One which
        // lost them the moment it got them may never have heard of it, and
        // still believe it has them: it is mapped anew all the same.
        function onWorkspaceFocused(output: string, switched: bool): void {
            root.switchedUntil = Date.now() + 1000;
            // The user moving from tag to tag, not a fight over the keys.
            root.bounces = [];
            if (switched) root.stale = true;
            if (root.lost || root.stale) root.later(150);
        }
    }

    Timer {
        id: delay
        onTriggered: {
            if (root.lost) root.ask("check");
            else if (root.stale && root.wanted && root.grabber !== null) root.grabber.remap();
            root.stale = false;
        }
    }

    // Short-lived, as it holds the lock of "gamesnack run".
    Process {
        id: query
        stdout: StdioCollector { id: reply }
        onExited: (exitCode, exitStatus) => root.answered(exitCode === 0 && exitStatus === 0, reply.text)
    }

    Timer {
        id: watchdog
        interval: 1000
        onTriggered: {
            if (query.running) query.running = false;
            else root.answered(false, "");
        }
    }
}
