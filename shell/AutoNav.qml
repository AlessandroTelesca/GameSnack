import QtQuick
import Quickshell
import "compositor"

// Turns navigation mode on while the desktop of GameSnack's output is the
// focused one and empty, and off when it no longer is. It only reads where the
// focus is and never moves it.
Scope {
    id: root

    required property Session session
    required property Adapter compositor
    required property string output
    // The setting.
    required property bool enabled
    // Whether the output is there to show anything on.
    required property bool shown

    // The current navigation mode was turned on here, not asked for.
    property bool auto: false
    // The user left navigation mode on this empty desktop: stay off.
    property bool held: false
    // A game was started and no window of it is there yet: stay off.
    property bool launched: false
    property bool dropping: false
    // A gamepad asked for navigation mode while it was held off. Should the keys
    // never come, as on a lock screen, it still is.
    property bool holdIfUnheard: false

    readonly property bool desktop: shown && compositor.automaticSupported && compositor.connected
        && compositor.focusedOutput === output && compositor.focusedWindowId === null && compositor.isEmpty(output)
    readonly property bool wanted: enabled && desktop && !held && !launched

    // Ends navigation mode for a cause the user did not choose as a way out, so
    // that it may come back by itself.
    function drop(reason: string): void {
        dropping = true;
        if (reason === "no focus" && holdIfUnheard) held = desktop;
        holdIfUnheard = false;
        session.endNav(reason);
        dropping = false;
    }

    // "nav off", which counts also while navigation mode is off already.
    function hold(): void {
        held = desktop;
        launched = false;
    }

    // Switched off on the settings page, the mode stays until that is closed, or
    // the keys would be gone from under the user's hands.
    function leave(): void {
        // Not for "held" or "launched", which are set just before the mode is
        // ended anyway.
        if (auto && !((enabled || session.settingsOpen) && desktop)) drop(desktop ? "setting" : "desktop left");
    }

    function forget(): void {
        held = false;
        launched = false;
        holdIfUnheard = false;
    }

    onDesktopChanged: {
        if (desktop) return;
        forget();
        // "wanted" says nothing of it with the setting off and the page open.
        leave();
    }
    onEnabledChanged: forget()
    onWantedChanged: {
        if (wanted) {
            settle.restart();
            return;
        }
        settle.stop();
        leave();
    }

    Connections {
        target: root.session

        function onNavStarted(): void {
            root.forget();
        }

        function onSettingsOpenChanged(): void {
            if (!root.session.settingsOpen) root.leave();
        }

        // Also without navigation mode: a click at rest may come first.
        function onLaunchingIdChanged(): void {
            root.launched = root.session.launchingId !== "";
        }

        function onNavEnded(goBack: bool): void {
            root.auto = false;
            if (!root.dropping) {
                // Of the ways out only a launch keeps the focus here. Should no
                // window come of it, the keys are wanted again.
                if (!goBack) root.launched = root.session.launchingId !== "";
                else if (root.desktop) root.held = true;
            }
            if (root.wanted) settle.restart();
        }
    }

    // Passing over an empty workspace, or one window replacing another, is not
    // an empty desktop yet.
    Timer {
        id: settle
        interval: 120
        onTriggered: {
            if (!root.wanted || root.session.navActive) return;
            root.auto = true;
            root.session.startNav();
        }
    }
}
