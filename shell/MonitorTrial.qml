import QtQuick
import Quickshell

// A change of the monitor on trial, as for display settings: unless it is kept
// within 15 s, GameSnack goes back. The new monitor may be off, turned away or
// covered by a window, and then there is nothing to press.
Scope {
    id: root

    required property Settings settings
    // The monitor to go back to, "" while nothing is on trial.
    property string from: ""
    property string to: ""
    readonly property bool active: from !== ""
    // Seconds left.
    property int remaining: 0
    // The variable is for the tests.
    readonly property int limit: Number(Quickshell.env("GAMESNACK_MONITOR_TRIAL_MS")) || 15000

    // Over without being kept: the settings are on their way back.
    signal returning

    function start(output: string): void {
        const current = settings.output;
        if (active || output === current || !settings.change({ output: output })) return;
        from = current;
        to = output;
        remaining = Math.ceil(limit / 1000);
    }

    function keep(): void {
        clear();
    }

    function revert(): void {
        if (!active) return;
        const back = from;
        returning();
        clear();
        settings.change({ output: back });
    }

    function clear(): void {
        from = "";
        to = "";
    }

    // The time counts from the change being in effect.
    Timer {
        id: expiry
        interval: root.limit
        running: root.active && root.settings.output === root.to
        onTriggered: root.revert()
    }

    Timer {
        interval: 1000
        repeat: true
        running: expiry.running
        onTriggered: root.remaining = Math.max(1, root.remaining - 1)
    }

    Connections {
        target: root.settings

        function onFailed(keys: var, message: string): void {
            if (keys.includes("output")) root.clear();
        }

        // Another one was chosen meanwhile, by hand: that stands.
        function onSaved(keys: var): void {
            if (root.active && keys.includes("output") && root.settings.output !== root.to) root.clear();
        }
    }
}
