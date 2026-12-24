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

    // Behind everything, where the ground has no picture.
    readonly property color ground: "#101014"

    // What settings.json says (see Settings.qml): the factor for the size of the
    // covers, and how much the pictures cover the wallpaper.
    property real cardSize: 1
    property real backdrop: 0.5
    // "backdrop" in its two halves. Up to the middle, which is the default, the
    // art and the shade come up over the wallpaper; from there on the ground
    // does behind them, until at 1 nothing of the wallpaper is left.
    readonly property real artCover: Math.min(1, 2 * backdrop)
    readonly property real groundCover: Math.max(0, 2 * backdrop - 1)

    // The one switch for animations, and their durations in milliseconds.
    property bool animations: true
    readonly property int move: animations ? 170 : 0
    // The variable is for the tests, which take pictures in the middle of one.
    readonly property int fade: animations ? Number(Quickshell.env("GAMESNACK_FADE_MS")) || 280 : 0
    // How long the pointer rests on a card before it is selected, and how long a
    // selection has to last before its art is loaded.
    readonly property int hoverDelay: 120
    readonly property int settleDelay: 120
}
