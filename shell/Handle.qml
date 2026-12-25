import QtQuick
import Quickshell
import Quickshell.Wayland
import "ui"

// What is left of GameSnack while it is put away: a thin bar at the right edge
// of its monitor, which brings it back. The surface is no larger than what
// takes the click, up to the very edge, and takes no keyboard.
PanelWindow {
    id: window

    signal asked

    readonly property int screenHeight: screen?.height ?? 0
    // The bar: its middle at 15% of the height, 9% long, a little off the edge.
    readonly property int barWidth: 5
    readonly property int barHeight: Math.round(screenHeight * 0.09)
    readonly property int edgeGap: 3
    // How much further than the bar clicks count, above and below.
    readonly property int reach: 12

    anchors {
        top: true
        right: true
    }
    margins.top: Math.max(0, Math.round(screenHeight * 0.15 - barHeight / 2) - reach)
    implicitWidth: 20
    implicitHeight: Math.max(1, barHeight + 2 * reach)
    // Reserves nothing, but stays clear of what bars reserve.
    exclusiveZone: 0
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "gamesnack-handle"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // Grey with a dark rim, to be seen on a bright and on a dark wallpaper.
    Rectangle {
        x: window.width - window.edgeGap - width
        y: window.reach
        width: window.barWidth
        height: window.barHeight
        radius: width / 2
        color: pointer.containsMouse ? Theme.style.handleHover : Theme.style.handle

        Rectangle {
            anchors.fill: parent
            anchors.margins: -1
            radius: width / 2
            color: "transparent"
            border.width: 1
            border.color: Theme.style.handleRim
        }
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        onClicked: window.asked()
    }
}
