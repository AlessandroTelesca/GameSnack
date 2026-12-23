import QtQuick
import Quickshell

// What the user is doing, independent of any window.
Scope {
    id: root

    property bool navActive: false
    // Counts navigation sessions, so that a key surface on its way out cannot
    // end the next one.
    property int navRound: 0
    property int selected: 0

    signal navStarted
    // goBack: nothing was done with the output, so the previous one can have the
    // focus again.
    signal navEnded(goBack: bool)

    // Placeholders until there is a library.
    readonly property var entries: [
        { title: "Sample Game 1", topColor: "#5566c8", bottomColor: "#171c48" },
        { title: "Sample Game 2", topColor: "#2f9e8f", bottomColor: "#0b2f33" },
        { title: "Sample Game 3", topColor: "#c2643f", bottomColor: "#3a1610" },
        { title: "Sample Game 4", topColor: "#9a4fb5", bottomColor: "#2a1038" },
        { title: "Sample Game 5", topColor: "#7f9440", bottomColor: "#232b10" }
    ]

    function startNav(): void {
        if (navActive) return;
        navRound++;
        navActive = true;
        console.info("gamesnack: nav on");
        navStarted();
    }

    // reason: "escape", "command", "no focus", "focus lost", "activated" or
    // "output gone".
    function endNav(reason: string): void {
        if (!navActive) return;
        navActive = false;
        console.info("gamesnack: nav off: " + reason);
        navEnded(reason === "escape" || reason === "command" || reason === "no focus");
    }

    function select(index: int): void {
        selected = Math.max(0, Math.min(entries.length - 1, index));
    }

    // Launching ends navigation mode. There is nothing to launch yet.
    function activate(index: int): void {
        select(index);
        console.info("gamesnack: activate " + selected);
        endNav("activated");
    }
}
