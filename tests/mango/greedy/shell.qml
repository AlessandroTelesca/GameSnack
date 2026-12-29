// Test helper, never part of GameSnack: an on-demand layer surface which maps
// itself anew whenever it loses the keyboard, to get it back.
import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    PanelWindow {
        id: greedy
        implicitWidth: 100
        implicitHeight: 50
        color: "#604040"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "test-greedy"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        Item {
            anchors.fill: parent
            focus: true
            readonly property bool focused: Window.active
            onFocusedChanged: {
                if (focused) console.info("greedy: has the keyboard");
                else again.restart();
            }
        }

        Timer {
            id: again
            interval: 20
            onTriggered: {
                greedy.visible = false;
                greedy.visible = true;
            }
        }
    }
}
