import QtQuick
import Quickshell
import Quickshell.Io
import "ui"

ShellRoot {
    id: root

    // Empty while the configured output is missing: never fall back to another one.
    readonly property var targetScreens: settings.ready
        ? Quickshell.screens.filter(screen => screen.name === settings.screenOf(settings.output))
        : []
    readonly property bool shown: layers.instances.length > 0
    // How many changes of the settings have worked and failed, for the tests.
    property int savedCount: 0
    property int failedCount: 0
    // The windows and others have properties called "session", "settings" and
    // "trial", which hide the ids there.
    readonly property Session sessionState: session
    readonly property Settings settingsState: settings
    readonly property MonitorTrial trialState: trial
    readonly property OwnGames ownGames: own
    // The monitor on which the settings page is to open again once GameSnack is
    // back on it, or "".
    property string comeBack: ""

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

    // GameSnack has moved. While the new monitor is on trial the settings page
    // asks about it there, with the keys and the pointer brought along.
    function followMonitor(): void {
        if (!shown) return;
        if (trial.active && settings.output === trial.to) {
            session.openSettings("");
        } else if (settings.output === comeBack) {
            comeBack = "";
            // Not over a window which has been given the focus meanwhile.
            if (niriState.focusedWindowId === null) session.openSettings("");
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
            search: session.search,
            settings: session.settingsOpen
        });
    }

    Settings {
        id: settings
        // The key surface and the way back belong to the old output.
        onOutputChanged: {
            autoNav.drop("output gone");
            Qt.callLater(root.followMonitor);
        }
        onSourcesEdited: scanner.scan()
        // Nothing is on its way any more, so there is no coming back left to wait
        // for, such as when "Go back" was quicker than the change. After the
        // above, which may still be due.
        onBusyChanged: if (!busy) Qt.callLater(() => root.comeBack = "")
    }

    MonitorTrial {
        id: trial
        settings: root.settingsState
        // To where the user was: on the page, or before a monitor which shows
        // nothing.
        onReturning: root.comeBack = session.settingsOpen || !root.shown ? from : ""
    }

    Binding {
        target: session
        property: "navAutomatic"
        value: autoNav.auto
    }

    // What is drawn reads these from the theme.
    Binding {
        target: Theme
        property: "animations"
        value: settings.animations
    }
    Binding {
        target: Theme
        property: "cardSize"
        value: settings.cardSize
    }
    Binding {
        target: Theme
        property: "backdrop"
        value: settings.backdrop
    }

    OwnGames {
        id: own
        onChanged: scanner.scan()
    }

    // Lives outside the window so that it survives the output going away.
    Session {
        id: session
        // Automatic mode is only on where the focus already is, and must never
        // move it, not even if the user leaves while niri is being asked.
        onNavStarted: if (!autoNav.auto) outputFocus.acquire(settings.output)
        onNavEnded: goBack => outputFocus.release(goBack)
        onArtWanted: artFetch.shownAgain()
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
        buttons: settings.buttons
        shown: root.shown
        keyboard: grabbers.instances.some(window => window.focused && window.round === session.navRound)
        onKeyboardChanged: if (keyboard) autoNav.holdIfUnheard = false
        automatic: autoNav.auto
        onNavRequested: page => {
            const held = autoNav.held;
            root.setNav(true);
            if (page) session.openSettings("");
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
            settings: root.settingsState
            trial: root.trialState
            own: root.ownGames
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

    // The settings, for the tests; the page talks to "settings" itself. Never
    // the key for SteamGridDB.
    IpcHandler {
        enabled: Quickshell.env("GAMESNACK_DEBUG") === "1"
        target: "gamesnack-settings"

        function get(): string {
            return JSON.stringify({
                output: settings.output, autoNavigation: settings.autoNavigation,
                onlineArtwork: settings.onlineArtwork, cardSize: settings.cardSize, backdrop: settings.backdrop,
                animations: settings.animations, sources: settings.sources, buttons: settings.buttons,
                hasArtworkKey: settings.hasArtworkKey, ignored: settings.ignored, fileError: settings.fileError,
                writable: settings.writable, writeProblem: settings.writeProblem, busy: settings.busy,
                error: settings.error, saved: root.savedCount, failed: root.failedCount, revision: settings.revision,
                outputs: settings.outputs,
                // As drawn and as the pad is read.
                theme: { animations: Theme.animations, move: Theme.move, cardSize: Theme.cardSize,
                    backdrop: Theme.backdrop },
                pad: padController.buttons
            });
        }

        // The rules, to compare with those of settings.sh.
        function rules(): string {
            return JSON.stringify({
                defaults: settings.defaults, ranges: settings.ranges, actions: settings.actionNames,
                fixed: settings.fixedButtons, required: settings.requiredActions
            });
        }

        // One change, or several at once as a slider makes them:
        // {"patches": [...]}. Answers what change() returned for each. Not a bare
        // array, which "qs ipc call" would take apart.
        function change(text: string): string {
            const data = JSON.parse(text);
            return JSON.stringify((data.patches ?? [data]).map(patch => settings.change(patch)));
        }
    }

    Connections {
        target: settings

        function onSaved(keys: var): void {
            root.savedCount++;
        }

        function onFailed(keys: var, message: string): void {
            root.failedCount++;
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

        // The settings page, with the navigation mode it needs.
        function openSettings(): string {
            if (root.shown) session.openSettings("");
            return root.statusJson();
        }
    }
}
