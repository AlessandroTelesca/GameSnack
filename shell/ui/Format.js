.pragma library

// A file URL for an absolute path, or "" for "".
function fileUrl(path) {
    return path ? "file://" + path.split("/").map(encodeURIComponent).join("/") : "";
}

// A hue between 0 and 1 that is always the same for the same id.
function hue(id) {
    let hash = 2166136261;
    for (let i = 0; i < id.length; i++)
        hash = Math.imul(hash ^ id.charCodeAt(i), 16777619);
    // Ids differ in their last digits: spread that over all bits.
    hash = Math.imul(hash ^ (hash >>> 15), 0x2c1b3c6d);
    hash = Math.imul(hash ^ (hash >>> 12), 0x297a2d39);
    hash ^= hash >>> 15;
    return (hash >>> 0) / 4294967296;
}

function lastPlayed(seconds, now) {
    if (!(seconds > 0)) return "";
    const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    const then = new Date(seconds * 1000);
    const day = date => Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) / 86400000;
    const days = day(now) - day(then);
    if (days <= 0) return "Played today";
    if (days === 1) return "Played yesterday";
    if (days < 7) return "Played " + days + " days ago";
    if (then.getFullYear() === now.getFullYear())
        return "Last played " + then.getDate() + " " + months[then.getMonth()];
    return "Last played " + months[then.getMonth()] + " " + then.getFullYear();
}

function playtime(minutes) {
    if (!(minutes > 0)) return "";
    if (minutes < 60) return Math.floor(minutes) + " min in total";
    return Math.floor(minutes / 60) + " h in total";
}

// What is known about a game, in one line.
function facts(game, now) {
    if (!game) return "";
    return [lastPlayed(game.lastPlayed, now), playtime(game.playtimeMin)].filter(part => part).join("  ·  ");
}
