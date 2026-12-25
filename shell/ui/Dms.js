.pragma library
.import "Colour.js" as Colour

// What DankMaterialShell's files say, checked: anything which is missing or not
// as expected is replaced. See DmsDesign.qml.

// The colours which are used, by their names in Material 3.
const names = ["primary", "on_primary", "surface", "surface_container", "surface_container_high",
    "surface_container_highest", "on_surface", "on_surface_variant", "outline", "outline_variant", "error"];

// Without DankMaterialShell: the baseline colours of Material 3.
const own = {
    dark: {
        primary: "#d0bcff", on_primary: "#381e72", surface: "#141218", surface_container: "#211f26",
        surface_container_high: "#2b2930", surface_container_highest: "#36343b", on_surface: "#e6e0e9",
        on_surface_variant: "#cac4d0", outline: "#938f99", outline_variant: "#49454f", error: "#f2b8b5"
    },
    light: {
        primary: "#6750a4", on_primary: "#ffffff", surface: "#fef7ff", surface_container: "#f3edf7",
        surface_container_high: "#ece6f0", surface_container_highest: "#e6e0e9", on_surface: "#1d1b20",
        on_surface_variant: "#49454f", outline: "#79747e", outline_variant: "#cac4d0", error: "#b3261e"
    }
};

function isObject(value) {
    return value !== null && typeof value === "object" && !Array.isArray(value);
}

function rgb(hex) {
    return {
        r: parseInt(hex.slice(1, 3), 16) / 255,
        g: parseInt(hex.slice(3, 5), 16) / 255,
        b: parseInt(hex.slice(5, 7), 16) / 255
    };
}

function parsed(colours) {
    const found = {};
    for (const name of names) {
        const value = colours[name];
        if (typeof value !== "string" || !/^#[0-9a-fA-F]{6}$/.test(value)) return null;
        found[name] = rgb(value);
    }
    return found;
}

// Of dms-colors.json as parsed, the colours of the mode "dark" or "light", or
// null if they are not all there or text could not be read in them.
function colours(data, mode) {
    const given = isObject(data) && isObject(data.colors) ? data.colors[mode] : null;
    const found = isObject(given) ? parsed(given) : null;
    if (found === null || Colour.contrast(found.on_surface, found.surface_container_highest) < 4.5
            || Colour.contrast(found.on_surface_variant, found.surface_container) < 4.5
            || Colour.contrast(found.on_primary, found.primary) < 3)
        return null;
    return found;
}

function palette(data, light) {
    const mode = light ? "light" : "dark";
    return colours(data, mode) ?? parsed(own[mode]);
}

// Of its settings.json as parsed, what a design takes.
function options(data) {
    const given = isObject(data) ? data : {};
    const number = (value, low, high, fallback) => typeof value === "number" && isFinite(value)
        ? Math.max(low, Math.min(high, value)) : fallback;
    const family = given.fontFamily;
    let transparency = given.popupTransparency;
    // Older versions stored percent.
    if (typeof transparency === "number" && transparency > 1) transparency /= 100;
    return {
        radius: number(given.cornerRadius, 0, 32, 12),
        family: typeof family === "string" && family !== "" ? family : "Inter Variable",
        weight: Math.round(number(given.fontWeight, 100, 900, 400)),
        scale: number(given.fontScale, 0.75, 1.5, 1),
        transparency: number(transparency, 0, 1, 1)
    };
}
