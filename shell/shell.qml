import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    id: root

    // Empty while the configured output is missing: never fall back to another one.
    readonly property var targetScreens: settings.ready
        ? Quickshell.screens.filter(screen => screen.name === settings.output)
        : []
    readonly property bool shown: layers.instances.length > 0
    // The windows have a property called "session", which hides the id there.
    readonly property Session sessionState: session

    onShownChanged: {
        if (!shown) autoNav.drop("output gone");
    }

    function setNav(active: bool): void {
        if (!active) {
            autoNav.hold();
            session.endNav("command");
        } else if (shown) {
            session.startNav();
        }
    }

    function statusJson(): string {
        return JSON.stringify({
            nav: session.navActive,
            selected: session.selected,
            selectedId: session.selectedId,
            games: session.entries.length,
            output: settings.output,
            visible: shown,
            category: session.category,
            search: session.search
        });
    }

    Settings {
        id: settings
        // The key surface and the way back belong to the old output.
        onOutputChanged: autoNav.drop("output gone")
    }

    // Lives outside the window so that it survives the output going away.
    Session {
        id: session
        // Automatic mode is only on where the focus already is, and must never
        // move it, not even if the user leaves while niri is being asked.
        onNavStarted: if (!autoNav.auto) outputFocus.acquire(settings.output)
        onNavEnded: goBack => outputFocus.release(goBack)
    }

    OutputFocus { id: outputFocus }

    Niri {
        id: niriState
        onWindowOpened: session.windowOpened()
        onWindowClosed: {
            scanner.windowClosed();
            session.windowClosed();
        }
    }

    Scanner {
        id: scanner
        onWritten: session.library.reload()
        onScanned: artFetch.scanned()
    }

    ArtFetch {
        id: artFetch
        allowed: settings.artworkAllowed
        revision: settings.revision
        games: session.library.games
        // The scan applies the new art to the library.
        onDownloaded: scanner.scan()
    }

    AutoNav {
        id: autoNav
        session: root.sessionState
        niri: niriState
        output: settings.output
        enabled: settings.ready && settings.autoNavigation
        shown: root.shown
    }

    // Some niri actions, "focus-window" among them, make another window active
    // and leave the keyboard on a layer surface. Automatic mode needs no such
    // help: it ends as soon as the desktop is not empty.
    Connections {
        target: niriState
        enabled: session.navActive && !autoNav.auto && outputFocus.ready

        function onWindowActivated(): void {
            autoNav.drop("focus lost");
        }

        function onWorkspaceFocused(output: string, switched: bool): void {
            // Moving to the configured output, which acquiring the keys does, is
            // not leaving it.
            if (output !== settings.output || switched) autoNav.drop("focus lost");
        }
    }

    Controller {
        id: padController
        session: root.sessionState
        niri: niriState
        shown: root.shown
        keyboard: grabbers.instances.some(window => window.focused && window.round === session.navRound)
        onKeyboardChanged: if (keyboard) autoNav.holdIfUnheard = false
        automatic: autoNav.auto
        onNavRequested: {
            const held = autoNav.held;
            root.setNav(true);
            // Starting the mode has lifted the hold.
            autoNav.holdIfUnheard = held;
        }
    }

    Variants {
        id: layers
        model: root.targetScreens

        DesktopLayer {
            required property var modelData
            screen: modelData
            session: root.sessionState
            controller: padController
        }
    }

    Variants {
        id: grabbers
        model: session.navActive && (autoNav.auto || outputFocus.ready) ? root.targetScreens : []

        KeyGrabber {
            required property var modelData
            screen: modelData
            session: root.sessionState
            automatic: autoNav.auto
            onDropped: reason => autoNav.drop(reason)
        }
    }

    IpcHandler {
        target: "gamesnack"

        function status(): string {
            return root.statusJson();
        }

        function navOn(): string {
            root.setNav(true);
            return root.statusJson();
        }

        function navOff(): string {
            root.setNav(false);
            return root.statusJson();
        }

        function navToggle(): string {
            root.setNav(!session.navActive);
            return root.statusJson();
        }
    }
}
