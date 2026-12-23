import QtQuick
import Quickshell
import Quickshell.Wayland

// Holds the keyboard during navigation mode, and exists only then. niri gives
// on-demand focus to a newly mapped surface, not to one that merely changes its
// keyboard interactivity, and remapping the cards would make them blink.
PanelWindow {
    id: window

    required property Session session
    // The navigation session this surface was made for.
    property int round: -1
    property bool hadFocus: false

    function end(reason: string): void {
        if (round === session.navRound) session.endNav(reason);
    }

    anchors {
        top: true
        left: true
    }
    implicitWidth: 1
    implicitHeight: 1
    exclusiveZone: 0
    color: "transparent"
    // An empty input region: the pointer goes through.
    mask: Region {}

    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "gamesnack-keys"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

    Component.onCompleted: round = session.navRound

    Item {
        focus: true

        // niri takes the focus away when the user focuses or opens a window,
        // clicks elsewhere or changes output or workspace.
        readonly property bool focused: Window.active
        onFocusedChanged: {
            if (focused) {
                window.hadFocus = true;
                console.info("gamesnack: nav has the keyboard");
            } else if (window.hadFocus) {
                window.end("focus lost");
            }
        }

        Keys.onPressed: event => {
            switch (event.key) {
            case Qt.Key_Left:
                window.session.select(window.session.selected - 1);
                break;
            case Qt.Key_Right:
                window.session.select(window.session.selected + 1);
                break;
            case Qt.Key_Return:
            case Qt.Key_Enter:
                window.session.activate(window.session.selected);
                break;
            case Qt.Key_Escape:
                window.end("escape");
                break;
            default:
                return;
            }
            event.accepted = true;
        }
    }

    // Better no navigation mode than one with dead keys.
    Timer {
        interval: 1000
        running: !window.hadFocus
        onTriggered: {
            console.warn("gamesnack: nav: no keyboard focus (fullscreen window or overview?), leaving navigation mode");
            window.end("no focus");
        }
    }
}
