pragma Singleton
import QtQuick
import Quickshell

// Colours, type and timing of everything that is drawn.
Singleton {
    readonly property color accent: "#f2b25c"
    readonly property color accentBright: "#ffc77a"
    readonly property color accentText: "#22160a"
    readonly property color text: "#f8f6f3"
    readonly property color textDim: "#e8e5e0"
    // Behind controls and panels, dark enough to carry text on any wallpaper.
    readonly property color chip: "#c40e0e11"
    readonly property color chipHover: "#e6363640"
    readonly property color panel: "#ec121216"
    readonly property color edge: "#2effffff"

    readonly property string font: {
        const installed = Qt.fontFamilies();
        return ["Inter", "Cantarell", "Noto Sans"].find(name => installed.includes(name)) ?? "sans-serif";
    }

    // What settings.json says (see Settings.qml): the factor for the size of the
    // covers, and how strongly art and shade cover the wallpaper.
    property real cardSize: 1
    property real backdrop: 1

    // The one switch for animations, and their durations in milliseconds.
    property bool animations: true
    readonly property int move: animations ? 170 : 0
    readonly property int fade: animations ? 280 : 0
    // How long the pointer rests on a card before it is selected, and how long a
    // selection has to last before its art is loaded.
    readonly property int hoverDelay: 120
    readonly property int settleDelay: 120
}
