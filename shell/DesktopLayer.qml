import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

// The visible surface and its input region. What is drawn lives in Shelf, and
// the keyboard in KeyGrabber: this surface never takes it.
PanelWindow {
    id: window

    required property Session session

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    // Reserves nothing, but stays clear of what bars reserve.
    exclusiveZone: 0
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "gamesnack"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // Input reaches only the hit items; everything else clicks through. A Region
    // follows its item's own x, y, width and height, not those of its parents.
    mask: Region {
        regions: hitRegions.instances
    }

    Variants {
        id: hitRegions
        model: shelf.hitItems

        Region {
            required property Item modelData
            item: modelData
        }
    }

    Shelf {
        id: shelf
        // Must stay at the window origin, see the mask.
        anchors.fill: parent
        session: window.session
    }

    // For the tests, which learn from it where things are.
    IpcHandler {
        enabled: Quickshell.env("GAMESNACK_DEBUG") === "1"
        target: "gamesnack-debug"

        function report(): string {
            return shelf.report();
        }

        function select(index: int): void {
            window.session.select(index);
        }
    }
}
