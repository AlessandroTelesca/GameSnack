import QtQuick

// What a design may change: colours, type, shapes, the geometry of the covers
// and what is drawn over a button. As it stands this is the design "classic";
// another one is a file which sets or overrides what it does differently, see
// DmsDesign.qml and docs/layer.md. Nothing here may use Theme, which holds it.
QtObject {
    id: design

    // Dark ink on a light ground.
    property bool light: false

    // ---------------------------------------------------------------- colours
    property color accent: "#f2b25c"
    property color accentBright: "#ffc77a"
    property color accentText: "#22160a"
    property color text: "#f8f6f3"
    property color textDim: "#e8e5e0"
    // Behind controls and panels, dark enough to carry text on any wallpaper.
    property color chip: "#c40e0e11"
    property color chipHover: "#e6363640"
    property color panel: "#ec121216"
    // The settings page, nearly opaque.
    property color paper: "#121216"
    property color edge: "#2effffff"
    // Behind everything, where the ground has no picture, and how much of it
    // lies over the ground's picture.
    property color ground: "#101014"
    property real groundWash: 0.6
    property color warning: accentBright
    // Behind the selected part of a text.
    property color selection: "#60f2b25c"

    // The shade behind the facts (Shade.qml): its colour and how much of it
    // there is at most, how wide it is in a wide window, from how far above the
    // play button it is full, as a part of the shorter side, and how much of it
    // stays behind the text whatever the art does, from 0 to 1.
    property color shade: "black"
    property real shadeAlpha: 0.6
    property real shadeSpan: 0.62
    property real shadeRise: 0.18
    property real shadeHold: 0
    // Around the letters of the facts and the logo, and of the line which says
    // that there are no games.
    property color halo: "black"
    property real haloStrength: 0.85
    property color emptyHalo: "#c0000000"

    // How far dimmed text is dimmed: 1 as written, 0 not at all.
    property real dimming: 1

    function soften(opacity: real): real {
        return 1 - (1 - opacity) * dimming;
    }

    // The tint of a game without a picture, from its hue.
    function tone(hue: real, saturation: real, lightness: real): color {
        return Qt.hsla(hue, saturation, lightness, 1);
    }

    // ---------------------------------------------------------------- type
    property string font: {
        const installed = Qt.fontFamilies();
        return ["Inter", "Cantarell", "Noto Sans"].find(name => installed.includes(name)) ?? "sans-serif";
    }
    property int regular: Font.Normal
    property int medium: Font.Medium
    property int strong: Font.DemiBold
    property int bold: Font.Bold

    // A size of type: "own" is what follows from the size of the window, "dp"
    // what a desktop shell would take, "unit" the shorter side of the window.
    function type(own: int, dp: int, unit: int): int {
        return own;
    }

    // ---------------------------------------------------------------- shapes
    // The corners of a thing of this height with text of this size. Roles:
    // "button", "icon", "chip" (a category), "segment", "tab", "tabs" (their
    // strip), "pill" (a small plate), "bar" (the search field), "panel", "row",
    // "field", "switch", "thumb" and "track".
    function radius(role: string, height: real, textSize: real): real {
        if (role === "panel" || role === "tabs") return Math.round(textSize * 0.9);
        if (role === "row") return Math.round(textSize * 0.6);
        if (role === "field") return Math.round(textSize * 0.5);
        return height / 2;
    }

    // ---------------------------------------------------------------- movement
    // Of a step along the row, in milliseconds.
    property int moveTime: 170

    // How much the hero art behind everything is blurred, from 0 to 1.
    property real artBlur: 0

    // ---------------------------------------------------------------- the covers
    // Height over width, the gap between them as a part of the width, and how
    // many the row holds at most.
    property real coverAspect: 1.5
    property real coverGap: 0.11
    property int coverPlaces: 5
    // The focus ring, as a part of the width of the selected cover.
    property real ringRatio: 0.022

    // The size of the cover "offset" places from the selected one, which is 0,
    // as a factor of the plain size. The row is laid out from these.
    function coverScale(offset: int): real {
        return offset === 0 ? 1.22 : 1;
    }

    // And how much wider than the shape of a cover it is, as a factor. Only the
    // selected one may be other than 1; in a narrow window it is cut to fit.
    function coverStretch(offset: int): real {
        return 1;
    }

    // Where a smaller cover stands: 0 on the floor, 0.5 half way up.
    property real coverLift: 0
    // The place in the row which the selected cover keeps while the keys and the
    // wheel step along, or -1: the row then moves only as far as it has to.
    property int coverLead: -1
    // The opacity of a cover in the row.
    function coverFade(offset: int): real {
        return 1;
    }

    // How much a cover "offset" places from the selected one is darkened, which
    // is left as it is.
    function coverShade(offset: int): real {
        return coverDim;
    }

    // The scale of the selected cover in a window of this height.
    function selectedScale(height: real): real {
        return coverScale(0);
    }

    // The least gap between covers, where the focus ring reaches "reach", and
    // what is kept free above the row on top of the usual, in such a window.
    function gapLeast(height: real, reach: int): int {
        return 0;
    }

    function barAir(height: real): int {
        return 0;
    }

    // Whether the cover which waits after the row is put so far out that the
    // window's edge cuts it.
    property bool peekCut: false
    // Whether the line which tells where the row is goes from edge to edge.
    property bool wideTrack: false
    // Whether the art in a tall window runs off the right edge, as in a wide one.
    property bool artBleeds: false
    // Whether the facts mark a favorite, which its cover does already.
    property bool factStar: true
    // Whether the arrows of the categories are drawn like the other signs, and
    // the sign which puts GameSnack away.
    property bool arrowIcons: false
    property string awayIcon: "right"

    // The covers which wait outside the row: how faintly they are seen, and
    // whether the one before it is, as the one after it always is.
    property real peekOpacity: 0.35
    property bool peekBefore: false
    // The selected cover is a wide card with the art and the logo of the game,
    // drawn by WideCover.qml; the facts above are then pills without the logo.
    property bool wideCard: false
    // How far a cover is turned while it moves, in degrees.
    property real coverTilt: 0
    // Where a new selection moves other covers under the pointer: how far it has
    // to get before it selects another, as a part of the width of a cover.
    property real hoverHold: 0
    // How far below a cover its shadow lies when it is selected, and how soft it
    // is, as parts of the width of a cover.
    property real glowDrop: 0.045
    property real glowBlur: 0.16
    // Panels are glass over a blurred picture of the game (Frost.qml).
    property bool frost: false

    function coverRadius(width: real, unit: int): real {
        return Math.round(width * 0.065);
    }

    property color ringColor: accent
    // Keeps the ring apart from a bright wallpaper.
    property color ringEdge: "#80000000"
    // Around the selected cover without the focus.
    property color restLine: "#80ffffff"
    property int restWidth: 1
    // Its line where the outline is set to none: always one which hardly shows.
    property color bareLine: restLine
    property color coverShadow: "#70000000"
    property color coverShadowSelected: "#a0000000"
    // Sets the unselected covers back a little.
    property color coverDimColor: "black"
    property real coverDim: 0.18
    property color coverText: text
    property color badge: "#d0101013"
    property color badgeEdge: "#40ffffff"
    property color scrollTrack: "#80909090"
    property color scrollThumb: text
    property color scrollRim: "#60000000"

    // ---------------------------------------------------------------- buttons
    function chipHeight(textSize: int): int {
        return Math.round(textSize * 2.05);
    }

    // Beside the contents of a chip, both sides together.
    function chipPadding(textSize: int): real {
        return textSize * 1.5;
    }

    // "marked": the current one; "filled": the current one with the focus.
    function chipFill(role: string, marked: bool, filled: bool, hovered: bool): color {
        return filled ? accent : hovered ? chipHover : chip;
    }

    function chipInk(role: string, marked: bool, filled: bool): color {
        return filled ? accentText : marked ? accent : text;
    }

    function chipNote(role: string, marked: bool, filled: bool): color {
        return filled ? accentText : textDim;
    }

    function chipEdge(role: string, marked: bool): color {
        return marked ? accent : edge;
    }

    function chipEdgeWidth(role: string, marked: bool, textSize: int): int {
        return marked ? Math.max(1, Math.round(textSize * 0.09)) : 1;
    }

    // A line under the current tab, and one under their strip.
    property bool tabLine: false

    function playHeight(textSize: int): int {
        return Math.round(textSize * 2.7);
    }

    property color playHover: accentBright
    property color buttonShadow: "#80000000"

    // Over the fill of a button or row, in its ink: how opaque under the
    // pointer, pressed and with the focus. See Decor.
    property real hoverLayer: 0
    property real pressLayer: 0
    property real focusLayer: 0
    // Drawn over every button and row, or null. It has a property "button",
    // the Decor, with "radius", "ink", "hovered", "pressed", "focused",
    // "marked" and "inset", and the signal "flashed". What it animates has to
    // come to rest. With "wideCard" the covers have one as well.
    property Component decoration: null
    // The decoration which is running its light, so that there is one at a time.
    property Item lapping: null
    // When the pointer was last seen to move, as DesktopLayer.qml tells, and to
    // press or let go, as Light.qml does.
    property real pointerMovedAt: 0
    property real pointerPressedAt: 0
    // It has just come to where it is: it moved, and has not pressed since. What
    // comes under a resting one, or one which has pressed, is not arrived at.
    function pointerCame(): bool {
        return Date.now() - pointerMovedAt < 150 && pointerMovedAt > pointerPressedAt;
    }
    // It is what happens now.
    function pointerActs(): bool {
        return Date.now() - Math.max(pointerMovedAt, pointerPressedAt) < 150;
    }
    // For the tests: how many lights are running, and the last ones which have
    // started, the latest last: [{x, y, w, h, quick}].
    property int lightsRunning: 0
    property int lightsStarted: 0
    property var lit: []

    function lightStarted(light: var): void {
        lit = lit.concat([light]).slice(-12);
        lightsStarted++;
    }

    // ---------------------------------------------------------------- settings
    // What the tabs of the page have around their text, together.
    function tabPadding(textSize: int): real {
        return chipPadding(textSize);
    }

    // The ring of the focused row, and how much further in its contents begin.
    function rowRingWidth(textSize: int): int {
        return Math.max(2, Math.round(textSize * 0.13));
    }

    function rowIndent(textSize: int): int {
        return 0;
    }

    // As parts of the size of the text: around the page, above and below what
    // is in a row, and between the rows.
    property real pagePadding: 0.9
    property real rowPadding: 0.55
    property real rowGap: 0.2
    property color rowFocus: "#24ffffff"
    // A row which is a button, and one which waits for something.
    property color rowPlate: "#14ffffff"
    property int rowPlateEdge: 1
    property color rowLit: "#40f2b25c"
    property color tabsFocus: "#24ffffff"
    property color marker: "#90ffffff"

    function switchWidth(textSize: int): int {
        return Math.round(textSize * 2.6);
    }

    function switchHeight(textSize: int): int {
        return Math.round(textSize * 1.4);
    }

    // Around the thumb of a switch which is on, and how much smaller it is off.
    function switchInset(textSize: int): int {
        return 3;
    }

    function thumbShrink(textSize: int): int {
        return 0;
    }

    property bool switchCheck: false
    property color switchOn: accent
    property color switchOff: "#40ffffff"
    property color switchOnEdge: accent
    property color switchOffEdge: "#70ffffff"
    property color thumbOn: accentText
    property color thumbOff: text

    function sliderHeight(textSize: int): int {
        return Math.round(textSize * 1.5);
    }

    function trackHeight(textSize: int): int {
        return Math.max(4, Math.round(textSize * 0.3));
    }

    function knobWidth(textSize: int): int {
        return Math.round(textSize * 1.15);
    }

    function knobHeight(textSize: int): int {
        return knobWidth(textSize);
    }

    function knobEdgeWidth(textSize: int): int {
        return 0;
    }

    property color track: "#60ffffff"
    property color trackOff: "#80ffffff"
    property color knob: text
    property color knobOff: "#909090"
    property color knobEdge: "transparent"

    function fieldHeight(textSize: int): int {
        return Math.round(textSize * 2.15);
    }

    property color field: "#60000000"
    property color fieldEdge: "#60ffffff"
    property int fieldFocusWidth: 1
    property color barField: panel

    // ---------------------------------------------------------------- the handle
    property color handle: "#c0a0a0a4"
    property color handleHover: "#f4d6d4d0"
    property color handleRim: "#90000000"
}
