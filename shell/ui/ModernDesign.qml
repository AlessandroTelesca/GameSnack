import QtQuick
import Quickshell
import "Colour.js" as Colour

// The design "modern": the selected game as a wide card among covers which get
// smaller away from it, glass instead of flat surfaces, an accent out of the
// picture of the game, and a light which runs round what is selected.
//
// The wallpaper belongs to another surface and cannot be blurred, so the glass
// is a tint and a blurred picture of the game (Frost.qml). How opaque it has to
// be for its text on any wallpaper follows from the colours.
Design {
    id: modern

    // Of the game which is shown, a picture or "" (Theme.art).
    property string art: ""
    property bool animations: true

    // ---------------------------------------------------------------- the accent
    // For a game without a picture and a grey one.
    readonly property color plain: "#9db8ff"
    property color wanted: plain
    // Of each picture what was found, "" for nothing: looked at once.
    property var known: ({})
    // The picture which is being looked at.
    property string asked: ""

    onArtChanged: look()
    Component.onCompleted: look()

    function look(): void {
        // Without a picture the last accent stays, as while nothing is shown.
        if (art === "") return;
        const found = known[art];
        if (found !== undefined) {
            wanted = found === "" ? plain : found;
        } else if (asked !== art) {
            asked = art;
            quantizer.source = art;
        }
    }

    function found(colours: var): void {
        if (colours.length === 0 || asked === "") return;
        const pick = Colour.accent(colours);
        known[asked] = pick === null ? "" : String(Qt.hsla(pick.h, pick.s, pick.l, 1));
        if (asked === art) look();
    }

    // Small: the colours of a picture are in a few of its pixels.
    property ColorQuantizer quantizer: ColorQuantizer {
        depth: 4
        rescaleSize: 64
        onColorsChanged: modern.found(colors)
    }

    accent: wanted
    Behavior on accent {
        enabled: modern.animations
        ColorAnimation { duration: 450 }
    }
    accentBright: Qt.lighter(accent, 1.18)
    accentText: "#0b0b12"

    // ---------------------------------------------------------------- the glass
    readonly property color tint: "#14141d"
    // What is worst for light text: a white wallpaper, or white art.
    readonly property real glass: Colour.cover(tint, Colour.white, textDim, 5.1)

    function paint(colour: color, alpha: real): color {
        return Qt.rgba(colour.r, colour.g, colour.b, alpha);
    }

    text: "#f7f7fb"
    textDim: "#dcdce8"
    // Dimmed text would be lost on glass.
    dimming: 0
    chip: paint(tint, glass)
    chipHover: paint("#30303f", Math.max(0.84, glass))
    panel: paint(tint, Math.max(0.76, glass))
    paper: paint(tint, 0.9)
    edge: "#2bffffff"
    ground: "#0d0d15"
    groundWash: 0.48
    warning: "#ffb38a"
    selection: paint(accent, 0.38)
    frost: true

    // The art behind is a mood, the wide card shows it sharp.
    artBlur: 0.55
    shadeAlpha: 0.56
    shadeSpan: 0.58
    shadeRise: 0.16

    medium: Font.Medium
    strong: Font.DemiBold
    bold: Font.ExtraBold

    function radius(role: string, height: real, textSize: real): real {
        if (role === "panel") return Math.min(height / 2, Math.round(textSize * 1.6));
        if (role === "tabs") return Math.min(height / 2, Math.round(textSize * 1.4));
        if (role === "row") return Math.min(height / 2, Math.round(textSize));
        if (role === "field") return Math.min(height / 2, Math.round(textSize));
        return height / 2;
    }

    // ---------------------------------------------------------------- the covers
    moveTime: 300
    coverGap: 0.09
    coverPlaces: 9
    ringRatio: 0.012
    wideCard: true
    coverLift: 0.5
    coverLead: 1
    coverTilt: 16
    hoverHold: 0.4
    peekOpacity: 0.22
    peekBefore: true
    glowDrop: 0.01
    glowBlur: 0.3

    function coverScale(offset: int): real {
        const away = Math.abs(offset);
        return away === 0 ? 1.32 : away === 1 ? 1 : away === 2 ? 0.88 : away === 3 ? 0.78 : away === 4 ? 0.7 : 0.64;
    }

    // Sixteen to nine, about.
    function coverStretch(offset: int): real {
        return offset === 0 ? 2.6 : 1;
    }

    function coverFade(offset: int): real {
        const away = Math.abs(offset);
        return away <= 1 ? 1 : away === 2 ? 0.9 : away === 3 ? 0.76 : away === 4 ? 0.6 : 0.46;
    }

    function coverRadius(width: real, unit: int): real {
        return Math.round(width * 0.075);
    }

    ringColor: accent
    ringEdge: "#73000000"
    restLine: "#52ffffff"
    coverShadow: "#78000000"
    coverShadowSelected: paint(accent, 0.62)
    coverDimColor: "#0a0a14"
    coverDim: 0.14
    badge: paint(tint, glass)
    badgeEdge: "#40ffffff"
    scrollTrack: "#70a0a0b4"
    scrollThumb: accent
    scrollRim: "#60000000"

    // ---------------------------------------------------------------- buttons
    function chipHeight(textSize: int): int {
        return Math.round(textSize * 2.3);
    }

    function chipPadding(textSize: int): real {
        return textSize * 1.75;
    }

    // Glass, and what is current or has the focus filled with the accent; the
    // current tab of the settings a paler plate.
    function chipFill(role: string, marked: bool, filled: bool, hovered: bool): color {
        if (role === "tab")
            return filled ? accent : marked ? "#2effffff" : hovered ? "#18ffffff" : "transparent";
        if (filled || marked) return hovered ? accentBright : accent;
        if (role === "segment" || role === "button") return hovered ? "#38ffffff" : "#1effffff";
        return hovered ? chipHover : chip;
    }

    function chipInk(role: string, marked: bool, filled: bool): color {
        return filled || (marked && role !== "tab") ? accentText : text;
    }

    function chipNote(role: string, marked: bool, filled: bool): color {
        return filled || (marked && role !== "tab") ? accentText : textDim;
    }

    function chipEdge(role: string, marked: bool): color {
        return role === "tab" || marked ? "transparent" : edge;
    }

    function chipEdgeWidth(role: string, marked: bool, textSize: int): int {
        return 1;
    }

    function playHeight(textSize: int): int {
        return Math.round(textSize * 2.95);
    }

    playHover: accentBright
    buttonShadow: "#73000000"

    decoration: Component {
        Light {}
    }

    // ---------------------------------------------------------------- settings
    pagePadding: 1.15
    rowPadding: 0.7
    rowGap: 0.3
    rowFocus: paint(accent, 0.16)
    rowPlate: "#14ffffff"
    rowLit: paint(accent, 0.28)
    tabsFocus: "#14ffffff"
    marker: "#80ffffff"

    function switchWidth(textSize: int): int {
        return Math.round(textSize * 3.1);
    }

    function switchHeight(textSize: int): int {
        return Math.round(textSize * 1.65);
    }

    function thumbShrink(textSize: int): int {
        return Math.round(textSize * 0.2);
    }

    switchOff: "#2effffff"
    switchOffEdge: "#55ffffff"
    thumbOn: accentText

    function trackHeight(textSize: int): int {
        return Math.max(6, Math.round(textSize * 0.45));
    }

    function knobWidth(textSize: int): int {
        return Math.round(textSize * 1.3);
    }

    track: "#3cffffff"
    knob: "#ffffff"
    function knobEdgeWidth(textSize: int): int {
        return Math.max(2, Math.round(textSize * 0.24));
    }

    knobEdge: accent

    function fieldHeight(textSize: int): int {
        return Math.round(textSize * 2.5);
    }

    field: "#66000000"
    fieldEdge: "#3cffffff"
    fieldFocusWidth: 2
    barField: paint(tint, glass)

    handle: paint(accent, 0.8)
    handleHover: accentBright
    handleRim: "#80000000"
}
