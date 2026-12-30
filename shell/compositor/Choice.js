.pragma library

// Which compositor this runs under: "niri", "mango", "hyprland" or "other". env
// gives the value of an environment variable by its name. backend/lib/compositor.sh has
// the same rule, and tests/compositor/choice.test.sh holds the two together.
//
// GAMESNACK_COMPOSITOR, if set, decides (for the tests, and as a way out should
// the rest be wrong). Else, in this order:
// 1. niri, if NIRI_SOCKET is that of the display this runs on: a niri nested in
//    another session, which has that session's other variables.
// 2. what XDG_CURRENT_DESKTOP names.
// 3. the variables a compositor sets for its programs. A NIRI_SOCKET which is
//    another display's is left over from elsewhere.
function compositor(env) {
    const value = name => String(env(name) ?? "");
    const forced = value("GAMESNACK_COMPOSITOR");
    if (forced !== "") return forced;

    // niri names it niri.<display>.<pid>.sock.
    const socket = value("NIRI_SOCKET");
    const match = socket.split("/").pop().match(/^niri\.(.+)\.[0-9]+\.sock$/);
    const theirs = match ? match[1] : "";
    const display = value("WAYLAND_DISPLAY").split("/").pop();
    if (theirs !== "" && theirs === display) return "niri";

    for (const name of value("XDG_CURRENT_DESKTOP").toLowerCase().split(":"))
        if (name === "niri" || name === "mango" || name === "hyprland") return name;

    if (value("MANGO_INSTANCE_SIGNATURE") !== "") return "mango";
    if (value("HYPRLAND_INSTANCE_SIGNATURE") !== "") return "hyprland";
    if (socket !== "" && (theirs === "" || display === "")) return "niri";
    return "other";
}
