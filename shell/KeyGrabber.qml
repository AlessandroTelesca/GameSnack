import QtQuick
import Quickshell
import Quickshell.Wayland

// Holds the keyboard during navigation mode, and exists only then. niri gives
// on-demand focus to a newly mapped surface, not to one that merely changes its
// keyboard interactivity, and remapping the cards would make them blink.
//
// Automatic mode asks for exclusive focus instead. On the bottom layer niri
// honours it only while no window has the focus, any other surface that wants
// the keys comes first, and they come back here when it is gone.
PanelWindow {
    id: window

    required property Session session
    required property bool automatic
    // The navigation session this surface was made for.
    property int round: -1
    property bool hadFocus: false

    // The keys are lost or never came: not a way out that the user chose.
    signal dropped(reason: string)

    function drop(reason: string): void {
        if (round === session.navRound) dropped(reason);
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
    WlrLayershell.keyboardFocus: automatic ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand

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
            } else if (window.hadFocus && !window.automatic) {
                window.drop("focus lost");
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
                if (window.round === window.session.navRound) window.session.endNav("escape");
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
        running: !window.hadFocus && !window.automatic
        onTriggered: {
            console.warn("gamesnack: nav: no keyboard focus (fullscreen window or overview?), leaving navigation mode");
            window.drop("no focus");
        }
    }
}
