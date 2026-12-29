pragma Singleton
import QtQuick
import Quickshell

// Colours, type and timing of everything that is drawn. What differs from one
// design to another is in "style" (Design.qml); the names used everywhere are
// repeated here.
Singleton {
    id: theme

    // "design" of the settings, for "dms" what DankMaterialShell has set, see
    // shell/Dms.qml, and for "modern" the picture of the game which is shown,
    // as a URL or "", and without one the hue it is drawn in, or -1.
    property string design: "dms"
    property var dmsFiles: null
    property string art: ""
    property real artHue: -1
    readonly property Design classic: Design {}
    readonly property Design dms: DmsDesign { files: theme.dmsFiles }
    readonly property Design modern: ModernDesign {
        art: theme.art
        hue: theme.artHue
        animations: theme.animations
    }
    readonly property Design style: design === "classic" ? classic : design === "modern" ? modern : dms

    readonly property color accent: style.accent
    readonly property color accentBright: style.accentBright
    readonly property color accentText: style.accentText
    readonly property color text: style.text
    readonly property color textDim: style.textDim
    readonly property color chip: style.chip
    readonly property color chipHover: style.chipHover
    readonly property color panel: style.panel
    readonly property color edge: style.edge
    readonly property color ground: style.ground
    readonly property string font: style.font
    readonly property int regular: style.regular
    readonly property int medium: style.medium
    readonly property int strong: style.strong
    readonly property int bold: style.bold

    // What settings.json says (see Settings.qml): the factors for the size of the
    // covers, of the selected one and of the others, and how much the pictures
    // cover the wallpaper.
    property real cardSize: 1
    property real selectedSize: 1
    // A factor on the thickness of the ring round the selected cover, "outline"
    // of the settings; 0 draws none.
    property real outline: 1
    // The ring of a cover whose grown width is "basis", which is also the gap
    // inside it. Never thinner than a pixel while there is one.
    function ringWidth(basis: real): int {
        if (outline <= 0) return 0;
        return Math.max(1, Math.round(Math.max(2, Math.round(basis * style.ringRatio)) * outline));
    }
    // The covers at the top and everything else below them: "cardPosition" of
    // the settings.
    property bool turned: false
    // What happens round what is selected in "modern": "light" of the settings,
    // which in a design is something else.
    property string lightStyle: "circle"
    // GameSnack is shown, and no window is on its workspace, as far as the compositor tells
    // (shell.qml). What moves without end stops otherwise.
    property bool awake: true
    property real backdrop: 0.5
    // "backdrop" in its two halves. Up to the middle, which is the default, the
    // art and the shade come up over the wallpaper; from there on the ground
    // does behind them, until at 1 nothing of the wallpaper is left.
    readonly property real artCover: Math.min(1, 2 * backdrop)
    readonly property real groundCover: Math.max(0, 2 * backdrop - 1)

    // What breathes (Light.qml): one thing at a time, a button before a cover,
    // and of each the one which has come last.
    property var breathers: []
    property Item breather: null

    function breathes(light: Item, wants: bool): void {
        const others = breathers.filter(other => other !== light);
        breathers = wants ? others.concat([light]) : others;
        let cover = null, button = null;
        for (const one of breathers) {
            if (one.cover) cover = one;
            else button = one;
        }
        breather = button ?? cover;
    }

    // The one switch for animations, and their durations in milliseconds.
    property bool animations: true
    readonly property int move: animations ? style.moveTime : 0
    // The variable is for the tests, which take pictures in the middle of one.
    readonly property int fade: animations ? Number(Quickshell.env("GAMESNACK_FADE_MS")) || 280 : 0
    // How much slower the light of "modern" runs than it does, for the tests.
    readonly property real lightSlow: Number(Quickshell.env("GAMESNACK_LIGHT_SLOW")) || 1
    // How long the pointer rests on a card before it is selected, and how long a
    // selection has to last before its art is loaded.
    readonly property int hoverDelay: 120
    readonly property int settleDelay: 120
}
