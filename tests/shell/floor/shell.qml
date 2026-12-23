// Test helper, never part of GameSnack: a surface below everything that logs
// the clicks reaching it, to prove that they go through what is above.
import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    PanelWindow {
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        exclusionMode: ExclusionMode.Ignore
        color: "#304020"
        WlrLayershell.layer: WlrLayer.Background
        WlrLayershell.namespace: "test-floor"

        MouseArea {
            anchors.fill: parent
            onClicked: mouse => console.info("floor: click " + Math.round(mouse.x) + " " + Math.round(mouse.y))
            onWheel: wheel => console.info("floor: wheel " + Math.round(wheel.x) + " " + Math.round(wheel.y))
        }
    }
}
