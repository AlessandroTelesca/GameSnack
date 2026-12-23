import QtQuick
import Quickshell

// What the user is doing, independent of any window.
Scope {
    id: root

    property bool navActive: false
    property int selected: 0

    // Placeholders until there is a library.
    readonly property var entries: [
        { title: "Sample Game 1", topColor: "#5566c8", bottomColor: "#171c48" },
        { title: "Sample Game 2", topColor: "#2f9e8f", bottomColor: "#0b2f33" },
        { title: "Sample Game 3", topColor: "#c2643f", bottomColor: "#3a1610" },
        { title: "Sample Game 4", topColor: "#9a4fb5", bottomColor: "#2a1038" },
        { title: "Sample Game 5", topColor: "#7f9440", bottomColor: "#232b10" }
    ]

    function select(index: int): void {
        selected = Math.max(0, Math.min(entries.length - 1, index));
    }

    // Launching ends navigation mode. There is nothing to launch yet.
    function activate(index: int): void {
        select(index);
        console.info("gamesnack: activate " + selected);
        navActive = false;
    }
}
