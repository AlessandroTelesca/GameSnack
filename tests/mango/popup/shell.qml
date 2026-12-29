// Test helper, never part of GameSnack: a layer surface which wants the
// keyboard, as a launcher does. POPUP_FOCUS: "exclusive" or "ondemand". It logs
// the keys it gets. Over IPC it lets go of the keyboard and stays.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    PanelWindow {
        id: popup
        implicitWidth: 200
        implicitHeight: 100
        color: "#404040"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "test-popup"
        WlrLayershell.keyboardFocus: Quickshell.env("POPUP_FOCUS") === "exclusive"
            ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand

        Item {
            anchors.fill: parent
            focus: true
            Keys.onPressed: event => console.info("popup: key " + event.key)
            readonly property bool focused: Window.active
            onFocusedChanged: if (focused) console.info("popup: has the keyboard")
        }
    }

    IpcHandler {
        target: "popup"

        function release(): void {
            popup.WlrLayershell.keyboardFocus = WlrKeyboardFocus.None;
        }
    }
}
