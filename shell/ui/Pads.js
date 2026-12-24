.pragma library

// How the buttons are printed on a pad of the Xbox kind.
const names = { a: "A", b: "B", x: "X", y: "Y", lb: "LB", rb: "RB", start: "Start", back: "Back", guide: "Guide" };

// The button which does that, by the map of the settings, "" if none does.
function button(map, action) {
    const key = Object.keys(names).find(key => map[key] === action);
    return key === undefined ? "" : names[key];
}
