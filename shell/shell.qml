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
        if (!shown) session.endNav("output gone");
    }

    function setNav(active: bool): void {
        if (!active) session.endNav("command");
        else if (shown) session.startNav();
    }

    function statusJson(): string {
        return JSON.stringify({
            nav: session.navActive,
            selected: session.selected,
            output: settings.output,
            visible: shown
        });
    }

    Settings {
        id: settings
        // The key surface and the way back belong to the old output.
        onOutputChanged: session.endNav("output gone")
    }

    // Lives outside the window so that it survives the output going away.
    Session {
        id: session
        onNavStarted: outputFocus.acquire(settings.output)
        onNavEnded: goBack => outputFocus.release(goBack)
    }

    OutputFocus { id: outputFocus }

    WindowWatch {
        active: session.navActive && outputFocus.ready
        onWindowActivated: session.endNav("focus lost")
    }

    Variants {
        id: layers
        model: root.targetScreens

        DesktopLayer {
            required property var modelData
            screen: modelData
            session: root.sessionState
        }
    }

    Variants {
        model: session.navActive && outputFocus.ready ? root.targetScreens : []

        KeyGrabber {
            required property var modelData
            screen: modelData
            session: root.sessionState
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
