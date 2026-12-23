import QtQuick
import Quickshell

// What the user is doing, independent of any window.
Scope {
    id: root

    property bool navActive: false
    // Counts navigation sessions, so that a key surface on its way out cannot
    // end the next one.
    property int navRound: 0
    // Index into "entries" of the selected game, and its id, which is what stays
    // when the list changes.
    property int selected: 0
    property string selectedId: ""
    // The games on offer, in order: those of the category, or the results of the
    // search. An entry is one of the library with "lastPlayed" counting our own
    // launches as well, and "launches", "favorite" and "hidden". Replaced, never
    // changed in place.
    property var entries: []
    // "all", "favorites", "recent", "source:NAME" or "hidden".
    property string category: "all"
    // [{key, name, count}] of those which have games, "all" always. Without
    // "hidden", which is not for the category bar.
    property var categories: [{ key: "all", name: "All", count: 0 }]
    // Not empty: "entries" are the games with every word of it, whatever the
    // category.
    property string search: ""
    property var hiddenGames: []
    readonly property alias favorites: userState.favorites
    readonly property var favoriteSet: new Set(userState.favorites)
    readonly property var hiddenSet: new Set(userState.hidden)
    readonly property alias library: library
    // The id of the game being started, "" if none. See Launcher.
    readonly property alias launchingId: launcher.launchingId

    readonly property int recentLimit: 20
    readonly property var sourceNames: ({ steam: "Steam", heroic: "Heroic", lutris: "Lutris",
        shortcuts: "Non-Steam", manual: "Manual" })

    // All games by id, and all of them in the default order.
    property var byId: new Map()
    property var ranked: []
    // Titles as the search compares them.
    property var folded: new Map()
    // Games just started keep their place for a while, so that nothing moves
    // under the pointer or during the launch: id -> the time they were sorted by.
    property var held: new Map()
    property double holdUntil: 0

    signal navStarted
    // goBack: nothing was done with the output, so the previous one can have the
    // focus again.
    signal navEnded(goBack: bool)
    // "entries", "selected" or both changed; emitted once they agree.
    signal changed

    function startNav(): void {
        if (navActive) return;
        // The desktop is being looked at again.
        if (release(false)) refresh(true);
        navRound++;
        navActive = true;
        console.info("gamesnack: nav on");
        navStarted();
    }

    // reason: "escape", "command", "no focus", "focus lost", "activated" or
    // "output gone".
    function endNav(reason: string): void {
        if (!navActive) return;
        navActive = false;
        console.info("gamesnack: nav off: " + reason);
        navEnded(reason === "escape" || reason === "command" || reason === "no focus");
    }

    function select(index: int): void {
        const next = Math.max(0, Math.min(entries.length - 1, index));
        if (next === selected) return;
        selected = next;
        selectedId = entries[next]?.id ?? "";
        changed();
    }

    // Launching ends navigation mode, so that the window of the game gets the
    // keyboard. An entry without a command leaves everything as it is.
    function activate(index: int): void {
        if (entries.length === 0) return;
        select(index);
        console.info("gamesnack: activate " + selected);
        if (launcher.launch(entries[selected])) endNav("activated");
    }

    function windowOpened(): void {
        launcher.windowOpened();
    }

    // A game may have ended. Not while one is on its way: windows of a launcher
    // come and go.
    function windowClosed(): void {
        if (launchingId === "" && release(false)) refresh(true);
    }

    function setCategory(key: string): void {
        if (key === "hidden" ? hiddenGames.length === 0 : !categories.some(other => other.key === key)) return;
        search = "";
        category = key;
        viewChanged();
    }

    function nextCategory(step: int): void {
        const at = categories.findIndex(other => other.key === category);
        const count = categories.length;
        setCategory(categories[(((at < 0 ? 0 : at + step) % count) + count) % count].key);
    }

    function setSearch(text: string): void {
        if (text === search) return;
        search = text;
        viewChanged();
    }

    function isFavorite(id: string): bool {
        return favoriteSet.has(id);
    }

    function toggleFavorite(id: string): void {
        userState.setFavorite(id, !isFavorite(id));
    }

    function isHidden(id: string): bool {
        return hiddenSet.has(id);
    }

    function setHidden(id: string, hidden: bool): void {
        userState.setHidden(id, hidden);
    }

    // Moves a favorite by "step" places among those shown in Favorites. The first
    // move fixes the order of all of them.
    function move(id: string, step: int): void {
        if (!isFavorite(id)) return;
        const shown = favoriteList().map(game => game.id);
        const from = shown.indexOf(id);
        const to = Math.max(0, Math.min(shown.length - 1, from + step));
        if (from < 0 || from === to) return;
        // All favorites in order: hidden games and those not in the library keep
        // their places. Those shown come in the same order as in Favorites.
        const sequence = Array.from(new Set(userState.order.filter(isFavorite).concat(shown, userState.favorites)));
        sequence.splice(sequence.indexOf(id), 1);
        sequence.splice(sequence.indexOf(shown[to]) + (step > 0 ? 1 : 0), 0, id);
        userState.setOrder(sequence);
    }

    function orderPlaces(): var {
        return new Map(userState.order.map((id, index) => [id, index]));
    }

    // Own order first, then the others as they come by default.
    function favoriteList(): var {
        const places = orderPlaces();
        return ranked.filter(game => !game.hidden && game.favorite)
            .map((game, index) => ({ game: game, at: places.get(game.id) ?? places.size + index }))
            .sort((a, b) => a.at - b.at)
            .map(item => item.game);
    }

    function sortTime(game: var): real {
        return held.get(game.id) ?? game.lastPlayed;
    }

    function recentList(visible: var): var {
        return visible.filter(game => sortTime(game) > 0).slice(0, recentLimit);
    }

    // Lets the games just started move to their places; unless forced, only once
    // the launch is over. True if anything was held.
    function release(force: bool): bool {
        if (held.size === 0 || (!force && Date.now() < holdUntil)) return false;
        held = new Map();
        return true;
    }

    function started(id: string): void {
        if (!held.has(id)) held.set(id, byId.get(id)?.lastPlayed ?? 0);
        holdUntil = Date.now() + launcher.wait;
        userState.recordLaunch(id);
    }

    // Everything derived from the library, the state and what is held.
    function prepare(): void {
        const favorite = new Set(userState.favorites);
        const hidden = new Set(userState.hidden);
        const next = new Map();
        // In the order of the titles, which decides between equal times.
        const all = library.games.map(game => {
            const last = Math.max(game.lastPlayed, userState.lastLaunch(game.id));
            const launches = userState.launchCount(game.id);
            let entry = byId.get(game.id);
            if (entry === undefined || entry.base !== game || entry.lastPlayed !== last || entry.launches !== launches
                    || entry.favorite !== favorite.has(game.id) || entry.hidden !== hidden.has(game.id)) {
                entry = Object.assign({}, game, { base: game, lastPlayed: last, launches: launches,
                    favorite: favorite.has(game.id), hidden: hidden.has(game.id) });
            }
            next.set(game.id, entry);
            return entry;
        });
        byId = next;
        const times = all.map(sortTime);
        ranked = all.map((game, index) => index).sort((a, b) => times[b] - times[a] || a - b).map(index => all[index]);

        const visible = ranked.filter(game => !game.hidden);
        const gone = ranked.filter(game => game.hidden);
        if (gone.length !== hiddenGames.length || gone.some((game, index) => game !== hiddenGames[index]))
            hiddenGames = gone;

        const sources = new Map();
        let favoriteCount = 0;
        for (const game of visible) {
            if (game.favorite) favoriteCount++;
            if (game.source !== "") sources.set(game.source, (sources.get(game.source) ?? 0) + 1);
        }
        const known = Object.keys(sourceNames);
        const place = name => known.includes(name) ? known.indexOf(name) : known.length;
        const found = [{ key: "all", name: "All", count: visible.length }];
        if (favoriteCount > 0) found.push({ key: "favorites", name: "Favorites", count: favoriteCount });
        const recent = recentList(visible).length;
        if (recent > 0) found.push({ key: "recent", name: "Recent", count: recent });
        for (const name of Array.from(sources.keys()).sort((a, b) => place(a) - place(b) || a.localeCompare(b)))
            found.push({
                key: "source:" + name,
                name: known.includes(name) ? sourceNames[name] : name[0].toUpperCase() + name.slice(1),
                count: sources.get(name)
            });
        if (JSON.stringify(found) !== JSON.stringify(categories)) categories = found;
        if (category === "hidden" ? gone.length === 0 : !found.some(other => other.key === category))
            category = "all";
    }

    // Without case, accents and apostrophes.
    function fold(text: string): string {
        const letters = { "ß": "ss", "æ": "ae", "œ": "oe", "ø": "o", "đ": "d", "ł": "l" };
        return text.normalize("NFD").replace(/[\u0300-\u036f'\u2018\u2019`\u00b4]/g, "").toLowerCase()
            .replace(/[ßæœøđł]/g, letter => letters[letter]);
    }

    function matches(words: var): var {
        return ranked.filter(game => {
            if (game.hidden) return false;
            let title = folded.get(game.title);
            if (title === undefined) folded.set(game.title, title = fold(game.title));
            return words.every(word => title.includes(word));
        });
    }

    function currentList(): var {
        const words = fold(search).split(/\s+/).filter(word => word !== "");
        if (words.length > 0) return matches(words);
        if (category === "hidden") return hiddenGames;
        if (category === "favorites") return favoriteList();
        const visible = ranked.filter(game => !game.hidden);
        if (category === "recent") return recentList(visible);
        if (category.startsWith("source:")) return visible.filter(game => game.source === category.slice(7));
        return visible;
    }

    // keep: the list is the same one, changed; otherwise the user asked for
    // another.
    function refresh(keep: bool): void {
        prepare();
        show(currentList(), keep);
    }

    function viewChanged(): void {
        if (release(true)) prepare();
        show(currentList(), false);
    }

    // A new list: the selection stays on the same game. If that is not in it, it
    // goes to the closest one in the old order that is, or to the first game of
    // another list.
    function show(list: var, keep: bool): void {
        if (list.length === entries.length && list.every((game, index) => game === entries[index])) return;
        const places = new Map(list.map((game, index) => [game.id, index]));
        let index = places.get(selectedId);
        for (let step = 1; keep && index === undefined && step < entries.length; step++)
            index = places.get(entries[selected + step]?.id) ?? places.get(entries[selected - step]?.id);
        if (index === undefined) index = keep ? Math.max(0, Math.min(list.length - 1, selected)) : 0;
        entries = list;
        selected = index;
        selectedId = list[index]?.id ?? "";
        changed();
    }

    Library {
        id: library
        onGamesChanged: {
            root.folded = new Map();
            root.release(false);
            root.refresh(true);
        }
    }

    UserState {
        id: userState
        onEdited: root.refresh(true)
    }

    Launcher {
        id: launcher
        onAccepted: id => root.started(id)
    }
}
