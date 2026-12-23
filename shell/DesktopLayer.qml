import QtQuick
import Quickshell
import Quickshell.Wayland

// Window, input and focus mechanics. What is drawn lives in Shelf.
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
    WlrLayershell.keyboardFocus: session.navActive ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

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
        focus: true

        Keys.onPressed: event => {
            if (!window.session.navActive) return;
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
                window.session.navActive = false;
                break;
            default:
                return;
            }
            event.accepted = true;
        }
    }
}
