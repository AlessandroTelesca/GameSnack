import QtQuick
import Quickshell
import Quickshell.Io
import "compositor"
import "ui"

ShellRoot {
    id: root

    // Empty while the configured output is missing: never fall back to another one.
    readonly property var targetScreens: settings.ready && session.stateReady && lookReady
        ? Quickshell.screens.filter(screen => screen.name === settings.screenOf(settings.output))
        : []
    // No surface before the design has what it is drawn with, which for "dms" is
    // what DankMaterialShell has set: the first frame must be the right one. Once
    // so, it stays, and a change of the design is drawn as it comes.
    property bool lookReady: false
    readonly property bool lookKnown: settings.ready && (settings.design !== "dms" || Theme.dmsFiles !== null)
    onLookKnownChanged: if (lookKnown) lookReady = true
    // GameSnack is on it, not put away.
    readonly property bool shown: layers.instances.length > 0 && !session.putAway
    // How far it has gone out to the right: 0 in place, 1 put away. It moves by
    // the clock: Qt's own animations and timers run ahead while a new surface
    // draws its first frames.
    property real slide: 0
    property real slideFrom: 0
    property double slideStart: 0
    readonly property real slideTo: session.putAway || arriving ? 1 : 0
    onSlideToChanged: {
        // At once without animations, and at the start.
        if (!session.stateReady || Theme.fade === 0) {
            mover.stop();
            slide = slideTo;
            return;
        }
        slideFrom = slide;
        slideStart = Date.now();
        mover.restart();
    }
    Component.onCompleted: {
        slide = slideTo;
        if (lookKnown) lookReady = true;
    }
    FrameAnimation {
        id: mover
        onTriggered: {
            const passed = Date.now() - root.slideStart;
            // Done, also should the clock have been set back.
            const t = passed >= 0 ? Math.min(1, passed / Theme.fade) : 1;
            root.slide = root.slideFrom + (root.slideTo - root.slideFrom) * (1 - Math.pow(1 - t, 3));
            if (t < 1) return;
            root.slide = root.slideTo;
            stop();
        }
    }
    // Brought back, but its new surface has drawn nothing yet: the way in starts
    // once it has, or most of it would be over before anything is seen.
    property bool arriving: false
    onSurfacedChanged: if (!surfaced) arriving = true
    // Its surface is there, also while it is on the way out.
    readonly property bool surfaced: !session.putAway || slide < 1
    // How many changes of the settings have worked and failed, for the tests.
    property int savedCount: 0
    property int failedCount: 0
    // The windows and others have properties called "session", "settings" and
    // "trial", which hide the ids there.
    readonly property Session sessionState: session
    readonly property Settings settingsState: settings
    readonly property MonitorTrial trialState: trial
    readonly property OwnGames ownGames: own
    readonly property Hotkeys hotkeysState: hotkeys
    // The adapter of the compositor this runs under.
    readonly property Adapter compositor: chosen.adapter
    // The monitor on which the settings page is to open again once GameSnack is
    // back on it, or "".
    property string comeBack: ""
    // The page was without the keyboard, and comes back without it.
    property bool comeBackQuietly: false

    onShownChanged: {
        if (!shown) autoNav.drop(session.putAway ? "put away" : "output gone");
    }

    // Asking for the mode brings GameSnack back first.
    function setNav(active: bool): void {
        if (!active) {
            autoNav.hold();
            session.endNav("command");
            return;
        }
        session.setPutAway(false);
        if (targetScreens.length > 0) session.startNav();
    }

    // As "gamesnack hide". The keys are being used, so the focus goes back to
    // where "nav" fetched it from, as after "nav off"; the button leaves it.
    function putAway(): void {
        session.endNav("command");
        session.setPutAway(true);
    }

    // GameSnack has moved. While the new monitor is on trial the settings page
    // asks about it there, with the keys and the pointer brought along.
    function followMonitor(): void {
        if (!shown) return;
        if (trial.active && settings.output === trial.to) {
            session.openSettings("");
        } else if (settings.output === comeBack) {
            comeBack = "";
            // The user is elsewhere: the page comes back and takes nothing.
            if (comeBackQuietly) session.settingsOpen = true;
            // Not over a window which has been given the focus meanwhile.
            else if (root.compositor.focusedWindowId === null) session.openSettings("");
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
            hidden: session.putAway,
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
        onReturning: {
            root.comeBackQuietly = session.settingsOpen && !session.navActive;
            root.comeBack = session.settingsOpen || !root.shown ? from : "";
        }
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
        property: "selectedSize"
        value: settings.selectedSize
    }
    Binding {
        target: Theme
        property: "outline"
        value: settings.outline
    }
    Binding {
        target: Theme
        property: "turned"
        value: settings.cardPosition === "top"
    }
    Binding {
        target: Theme
        property: "lightStyle"
        value: settings.light
    }
    Binding {
        target: Theme
        property: "awake"
        value: root.shown
            && !(root.compositor.connected && !root.compositor.isEmpty(settings.screenOf(settings.output)))
    }
    Binding {
        target: Theme
        property: "backdrop"
        value: settings.backdrop
    }
    Binding {
        target: Theme
        property: "design"
        value: settings.design
    }

    // What DankMaterialShell has set, read and watched only for the design which
    // takes it.
    LazyLoader {
        id: dmsFiles
        active: settings.design === "dms"
        component: Dms {}
    }
    Binding {
        target: Theme
        property: "dmsFiles"
        value: dmsFiles.item ? dmsFiles.item.values : null
    }

    OwnGames {
        id: own
        onChanged: scanner.scan()
    }

    Hotkeys { id: hotkeys }

    // Lives outside the window so that it survives the output going away.
    Session {
        id: session
        // Automatic mode is only on where the focus already is, and must never
        // move it, not even if the user leaves while the compositor is being asked.
        onNavStarted: if (!autoNav.auto) outputFocus.acquire(settings.output)
        onNavEnded: goBack => outputFocus.release(goBack)
        onArtWanted: artFetch.shownAgain()
    }

    OutputFocus {
        id: outputFocus
        compositor: root.compositor
    }

    Compositor { id: chosen }

    Connections {
        target: root.compositor

        function onWindowOpened(): void {
            session.windowOpened();
        }

        function onWindowClosed(): void {
            scanner.windowClosed();
            session.windowClosed();
        }
    }

    Binding {
        target: root.compositor
        property: "keysHeld"
        value: grabbers.instances.some(window => window.focused)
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
        compositor: root.compositor
        output: settings.output
        enabled: settings.ready && settings.autoNavigation
        shown: root.shown
    }

    // Another window may be made active while the keyboard stays on a layer
    // surface (see Niri.qml). Automatic mode needs no such help: it ends as soon
    // as the desktop is not empty.
    Connections {
        target: root.compositor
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
        compositor: root.compositor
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
        model: root.surfaced ? root.targetScreens : []

        DesktopLayer {
            required property var modelData
            screen: modelData
            slide: root.slide
            arriving: root.arriving
            onDrawn: root.arriving = false
            session: root.sessionState
            controller: padController
            settings: root.settingsState
            trial: root.trialState
            own: root.ownGames
            hotkeys: root.hotkeysState
        }
    }

    // Should the surface draw nothing, as with the output missing.
    Timer {
        interval: 500
        running: root.arriving && !session.putAway
        onTriggered: root.arriving = false
    }

    // All that is there while GameSnack is put away.
    Variants {
        model: session.putAway ? root.targetScreens : []

        Handle {
            required property var modelData
            screen: modelData
            // Later, as this takes the handle away.
            onAsked: Qt.callLater(session.setPutAway, false)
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
            autoFocus: root.compositor.autoFocus
            keysComeBack: root.compositor.keysComeBack
            onDropped: reason => autoNav.drop(reason)
        }
    }

    // Brings the keys back to automatic mode where the compositor does not.
    LazyLoader {
        active: !root.compositor.keysComeBack
        component: KeyReturn {
            compositor: root.compositor
            grabber: grabbers.instances[0] ?? null
            wanted: session.navActive && autoNav.auto && autoNav.desktop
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
                outline: settings.outline,
                selectedSize: settings.selectedSize, selectedSizeSet: settings.selectedSizeSet,
                cardPosition: settings.cardPosition, light: settings.light,
                animations: settings.animations, design: settings.design, sources: settings.sources, buttons: settings.buttons,
                hasArtworkKey: settings.hasArtworkKey, ignored: settings.ignored, fileError: settings.fileError,
                writable: settings.writable, writeProblem: settings.writeProblem, busy: settings.busy,
                error: settings.error, saved: root.savedCount, failed: root.failedCount, revision: settings.revision,
                outputs: settings.outputs,
                // As drawn and as the pad is read.
                theme: { animations: Theme.animations, move: Theme.move, cardSize: Theme.cardSize,
                    selectedSize: Theme.selectedSize, outline: Theme.outline, turned: Theme.turned,
                    light: Theme.lightStyle,
                    awake: Theme.awake, backdrop: Theme.backdrop, design: Theme.design },
                pad: padController.buttons
            });
        }

        // The rules, to compare with those of settings.sh.
        function rules(): string {
            return JSON.stringify({
                defaults: settings.defaults, ranges: settings.ranges, actions: settings.actionNames,
                fixed: settings.fixedButtons, required: settings.requiredActions, designs: settings.designs,
                lights: settings.lights, positions: settings.positions
            });
        }

        // What breathes: where it is and how bright, 0 to 1.
        function breath(): string {
            const light = Theme.breather;
            const at = light ? light.mapToItem(null, 0, 0) : null;
            return JSON.stringify(light ? { rect: { x: at.x, y: at.y, w: light.width, h: light.height },
                cover: light.cover, level: light.level, step: light.breathStep, wanting: Theme.breathers.length }
                : { rect: null, wanting: Theme.breathers.length });
        }

        // What is drawn with, as the design has it.
        function look(): string {
            const style = Theme.style;
            const hex = color => String(color);
            return JSON.stringify({
                design: Theme.design, light: style.light, font: Theme.font, regular: Theme.regular,
                radius: style.radius("panel", 1000, 14), buttonRadius: style.radius("button", 1000, 14),
                type: style.type(1000, 14, 1080), accent: hex(Theme.accent), accentText: hex(Theme.accentText),
                text: hex(Theme.text), textDim: hex(Theme.textDim), chip: hex(Theme.chip), panel: hex(Theme.panel),
                paper: hex(style.paper), shade: hex(style.shade), shadeAlpha: style.shadeAlpha,
                ground: hex(Theme.ground), files: Theme.dmsFiles !== null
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
            session.setPutAway(false);
            if (root.targetScreens.length > 0) session.openSettings("");
            return root.statusJson();
        }

        function hideShelf(): string {
            root.putAway();
            return root.statusJson();
        }

        // Not "show", which "qs ipc call" takes for its own command.
        function showShelf(): string {
            session.setPutAway(false);
            return root.statusJson();
        }

        function toggleShelf(): string {
            return session.putAway ? showShelf() : hideShelf();
        }
    }
}
