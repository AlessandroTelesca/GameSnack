import QtQuick
import "Colour.js" as Colour
import "Dms.js" as Dms

// The design "dms": as DankMaterialShell draws, with its colours, light or dark,
// its corners and its type. Flat Material 3 surfaces, the current thing in
// "primary", a layer of the ink for hover, press and focus.
//
// Text has to be readable on any wallpaper: how opaque the panels and the shade
// are follows from the colours.
Design {
    id: dms

    // What its files say (shell/Dms.qml), null while they are not read.
    property var files: null
    readonly property var given: Dms.options(files?.settings)
    readonly property var md: Dms.palette(files?.colors, light)
    // The wallpaper which is worst for the text.
    readonly property var worst: light ? Colour.black : Colour.white
    // Of panels and chips: DankMaterialShell's "popupTransparency", but no less
    // than keeps their text readable.
    readonly property real solid: {
        let least = given.transparency;
        for (const base of [md.surface_container, md.surface_container_high])
            for (const ink of [md.on_surface_variant, md.primary, md.error])
                least = Math.max(least, Colour.cover(base, worst, ink, 4.6));
        return least;
    }

    function paint(colour: var, alpha: real): color {
        return Qt.rgba(colour.r, colour.g, colour.b, alpha);
    }

    light: files?.session?.isLightMode === true

    accent: paint(md.primary, 1)
    accentBright: accent
    accentText: paint(md.on_primary, 1)
    text: paint(md.on_surface, 1)
    textDim: paint(md.on_surface_variant, 1)
    chip: paint(md.surface_container, solid)
    chipHover: paint(md.surface_container_high, solid)
    panel: paint(md.surface_container, solid)
    paper: panel
    edge: paint(md.outline_variant, 0.8)
    ground: paint(md.surface, 1)
    groundWash: light ? 0.7 : 0.6
    warning: paint(md.error, 1)
    selection: paint(md.primary, 0.35)

    shade: ground
    // More than the text needs in light: less of it is a grey haze.
    shadeAlpha: Math.max(light ? 0.74 : 0.66, Colour.cover(md.surface, worst, md.on_surface, 4.8))
    shadeSpan: 0.72
    shadeRise: 0.24
    shadeHold: 1
    halo: ground
    haloStrength: 0.9
    emptyHalo: ground
    dimming: 0

    function tone(hue: real, saturation: real, lightness: real): color {
        return Qt.hsla(hue, saturation * 0.8, light ? 1 - lightness * 0.5 : lightness, 1);
    }

    // Its own font, which without it may be installed under its plain name.
    font: {
        const installed = Qt.fontFamilies();
        const wanted = [given.family, given.family.replace(/ Variable$/, ""), "Inter", "Cantarell", "Noto Sans"];
        return wanted.find(name => installed.includes(name)) ?? "sans-serif";
    }
    regular: given.weight
    medium: Math.max(500, given.weight)
    strong: Math.max(500, given.weight)
    bold: Math.max(700, given.weight)

    // The sizes of a desktop shell, larger in a large window, and never much
    // larger than what the window has room for. A large screen is read from
    // across a room: up to a third larger, from none of it in a window 450 high.
    function type(own: int, dp: int, unit: int): int {
        const far = Math.max(0, Math.min(1, (unit - 450) / 630));
        return Math.min(Math.round(dp * (1 + far / 3) * given.scale * Math.max(1, unit / 1080)),
                        Math.round(own * (1.2 + 0.15 * far)));
    }

    // "cornerRadius" is for text of 14. What stands in the row of the categories
    // has the shape of its chips, as DankMaterialShell draws filter chips.
    function radius(role: string, height: real, textSize: real): real {
        if (role === "chip" || role === "icon") return height / 2;
        return Math.min(height / 2, Math.round(given.radius * textSize / 14));
    }

    function coverRadius(width: real, unit: int): real {
        return Math.min(Math.round(width * 0.12), Math.round(given.radius * Math.max(1, unit / 1080)));
    }

    ringEdge: paint(md.surface, 0.8)
    restLine: accent
    restWidth: 2
    bareLine: "#52ffffff"
    coverShadow: "#40000000"
    coverShadowSelected: "#60000000"
    badge: paint(md.surface_container, solid)
    badgeEdge: edge
    scrollTrack: paint(md.on_surface, 0.3)
    scrollThumb: accent
    scrollRim: paint(md.surface, 0.6)

    function chipHeight(textSize: int): int {
        return Math.round(textSize * 2.2);
    }

    function chipPadding(textSize: int): real {
        return textSize * 1.65;
    }

    // Less than on a chip: a tab is text over a line, and the sections of the
    // settings are to fit on one without the page taking most of the window.
    function tabPadding(textSize: int): real {
        return textSize;
    }

    // Under the ink of a button or chip, opaque enough to carry it.
    readonly property real filling: Math.max(solid, Colour.cover(md.surface_container_highest, worst, md.on_surface_variant, 4.6))

    // Tabs are text over a line; chips and buttons are filled, the current one
    // with "primary". What may stand on the wallpaper also has an edge: a fill
    // alone is lost on art of its own brightness.
    function chipFill(role: string, marked: bool, filled: bool, hovered: bool): color {
        if (role === "tab") return filled ? paint(md.primary, focusLayer) : "transparent";
        if (marked) return accent;
        if (role === "button" || role === "segment") return paint(md.surface_container_highest, 1);
        return paint(md.surface_container_highest, filling);
    }

    function chipInk(role: string, marked: bool, filled: bool): color {
        if (role === "tab") return marked ? accent : text;
        return marked ? accentText : role === "chip" ? textDim : text;
    }

    function chipNote(role: string, marked: bool, filled: bool): color {
        return marked && role !== "tab" ? accentText : textDim;
    }

    function chipEdge(role: string, marked: bool): color {
        return chipEdgeWidth(role, marked, 0) > 0 ? paint(md.outline, 1) : "transparent";
    }

    function chipEdgeWidth(role: string, marked: bool, textSize: int): int {
        return !marked && (role === "chip" || role === "icon") ? 1 : 0;
    }

    tabLine: true

    function playHeight(textSize: int): int {
        return Math.round(textSize * 2.4);
    }

    playHover: accent
    buttonShadow: "#40000000"
    hoverLayer: 0.08
    pressLayer: 0.12
    focusLayer: 0.16

    pagePadding: 1.15
    rowPadding: 0.75
    rowGap: 0.3
    // Faint, or the chips on the row would be lost in it: the ring says it too.
    rowFocus: paint(md.primary, 0.07)
    rowPlate: paint(md.surface_container_high, 1)
    rowPlateEdge: 0
    rowLit: paint(md.primary, 0.16)
    tabsFocus: paint(md.primary, 0.08)
    marker: paint(md.outline, 0.7)

    function switchWidth(textSize: int): int {
        return Math.round(textSize * 52 / 14);
    }

    function switchHeight(textSize: int): int {
        return Math.round(textSize * 30 / 14);
    }

    function switchInset(textSize: int): int {
        return Math.round(textSize * 3 / 14);
    }

    function thumbShrink(textSize: int): int {
        return Math.round(textSize * 4 / 14);
    }

    switchCheck: true
    switchOff: paint(md.surface_container_highest, 1)
    switchOffEdge: paint(md.outline, 1)
    thumbOn: paint(md.surface, 1)
    thumbOff: paint(md.outline, 1)

    function sliderHeight(textSize: int): int {
        return Math.round(textSize * 2);
    }

    function trackHeight(textSize: int): int {
        return Math.round(textSize * 12 / 14);
    }

    function knobWidth(textSize: int): int {
        return Math.round(textSize * 10 / 14);
    }

    function knobHeight(textSize: int): int {
        return Math.round(textSize * 26 / 14);
    }

    function knobEdgeWidth(textSize: int): int {
        return Math.round(textSize * 3 / 14);
    }

    track: paint(md.outline, 0.45)
    trackOff: paint(md.outline, 0.7)
    knob: accent
    knobOff: paint(md.outline, 1)
    knobEdge: paint(md.surface_container, 1)

    function fieldHeight(textSize: int): int {
        return Math.round(textSize * 2.5);
    }

    field: paint(md.surface_container_high, 1)
    fieldEdge: paint(md.outline_variant, 1)
    fieldFocusWidth: 2
    barField: paint(md.surface_container_high, solid)

    handle: paint(md.primary, 0.85)
    handleHover: accent
    handleRim: paint(md.surface, 0.8)
}
