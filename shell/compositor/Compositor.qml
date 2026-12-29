import QtQuick
import Quickshell
import "Choice.js" as Choice

// Makes the adapter for the compositor this runs under. It stays the same for
// as long as GameSnack does.
Scope {
    id: root

    // "niri", "mango" or "other".
    readonly property string name: Choice.compositor(variable => Quickshell.env(variable))
    readonly property Adapter adapter: (name === "niri" ? niri : name === "mango" ? mango : generic).createObject(root)

    Component {
        id: niri
        Niri {}
    }
    Component {
        id: mango
        Mango {}
    }
    Component {
        id: generic
        Generic {}
    }
}
