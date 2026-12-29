import QtQuick
import Quickshell
import "Choice.js" as Choice

// Makes the adapter for the compositor this runs under. It stays the same for
// as long as GameSnack does.
Scope {
    id: root

    // "niri", "mango" or "other".
    readonly property string name: Choice.compositor(variable => Quickshell.env(variable))
    // Mango has no adapter of its own yet.
    readonly property Adapter adapter: (name === "niri" ? niri : generic).createObject(root)

    Component {
        id: niri
        Niri {}
    }
    Component {
        id: generic
        Generic {}
    }
}
