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
    // The search field takes what is typed.
    property bool searching: false
    // What an input method is composing in the field, its cursor and selection.
    property string preedit: ""
    property int cursor: 0
    property int selectionStart: 0
    property int selectionEnd: 0
    // The panel with the facts of the selected game.
    property bool detailsOpen: false
    // GameSnack is put away, by its button or "gamesnack hide": nothing but the
    // handle is there, and no navigation mode. Kept in state.json.
    readonly property alias putAway: userState.putAway
    // Whether that is known, so that nothing shows which should not.
    readonly property alias stateReady: userState.ready
    // The settings page is open. While it is, the functions of the keys and the
    // pad below are its own, and nothing happens on the shelf. It has the keys
    // only in navigation mode: losing those leaves it as it is, and a press on
    // it fetches them again.
    property bool settingsOpen: false
    // The section it was asked to open on, "" for the first one.
    property string settingsSection: ""
    // The settings page waits for a combination of keys, which then goes to it
    // whole and does nothing else.
    property bool keyWanted: false
    signal keyTaken(key: int, scan: int, mods: int)
    // Navigation mode turned itself on (see AutoNav).
    property bool navAutomatic: false
    // The text field of the settings page which is being typed into. What it
    // holds may be a key or a command, so no report or log may hold "text".
    readonly property alias entry: entryState
    // The last input came from a gamepad, and how many there are, as far as is
    // known (see Controller).
    property bool padActive: false
    property int padCount: 0
    // Games hidden with hide(), the latest last, which undoHide() brings back.
    property var undoable: []
    readonly property string undoTitle: byId.get(undoable[undoable.length - 1])?.title ?? ""
    // The game which could not be started and why, for the message; "" if none.
    property string failedTitle: ""
    property string failedReason: ""
    // How many games a page is; the shelf knows.
    property int pageSize: 5
    // The search ends as soon as the launch under way is over.
    property bool searchEnds: false
    property var hiddenGames: []
    readonly property alias favorites: userState.favorites
    readonly property var favoriteSet: new Set(userState.favorites)
    readonly property var hiddenSet: new Set(userState.hidden)
    readonly property alias library: library
    // The id of the game being started, "" if none. See Launcher.
    readonly property alias launchingId: launcher.launchingId

    readonly property int recentLimit: 20
    readonly property var sourceNames: ({ steam: "Steam", heroic: "Heroic", lutris: "Lutris",
        shortcuts: "Non-Steam", manual: "Your games" })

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
    // The pointer was pressed on a control, which may have taken the keyboard.
    signal keysTaken
    // "entries", "selected" or both changed; emitted once they agree.
    signal changed
    // For the settings page: "up", "down", "left", "right", "first", "last",
    // "page", "section", "accept", "back", "close" or "reset".
    signal pageInput(name: string, step: int)
    // A hidden game is shown again, and lacks some of its art.
    signal artWanted
    // "play", "favorite" or "hide" has been asked for, by whatever means, for a
    // design which shows it on its button.
    signal acted(name: string)

    function setPutAway(on: bool): void {
        userState.setPutAway(on);
    }

    // However it was put away, also by a change of the file: what is open goes.
    onPutAwayChanged: {
        if (!putAway) return;
        endNav("put away");
        searching = false;
        detailsOpen = false;
        searchEnds = search !== "";
        endSearch();
    }

    function startNav(): void {
        if (navActive || putAway) return;
        // The desktop is being looked at again.
        if (release(false)) refresh(true);
        searchEnds = false;
        navRound++;
        navActive = true;
        console.info("gamesnack: nav on");
        navStarted();
    }

    // reason: "escape", "command", "no focus", "focus lost", "desktop left",
    // "setting", "activated", "put away" or "output gone".
    function endNav(reason: string): void {
        // A wish to have the page gone as well, or nowhere left to show it. Also
        // while the keys are not here.
        if (reason === "command" || reason === "put away" || reason === "output gone") settingsOpen = false;
        if (!navActive) return;
        navActive = false;
        console.info("gamesnack: nav off: " + reason);
        searching = false;
        detailsOpen = false;
        // What an input method was composing has gone with the key surface.
        entryState.preedit = "";
        // Without the keyboard nothing can edit a search, and a shelf which shows
        // only its results would look as if games were gone. After a launch they
        // stay until it is over, so that nothing moves meanwhile.
        searchEnds = search !== "";
        if (reason !== "activated" || launchingId === "") endSearch();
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
        if (entries.length === 0 || settingsOpen) return;
        select(index);
        console.info("gamesnack: activate " + selected);
        acted("play");
        if (!launcher.launch(entries[selected])) return;
        forgetFailure();
        detailsOpen = false;
        endNav("activated");
    }

    function endSearch(): void {
        if (!searchEnds) return;
        searchEnds = false;
        if (navActive || search === "") return;
        search = "";
        refresh(true);
    }

    // A press on the page without the keyboard: the user is here.
    onKeysTaken: if (settingsOpen) startNav()

    // With the keyboard, so this turns navigation mode on. An open page stays
    // as it is.
    function openSettings(section: string): void {
        if (putAway) return;
        startNav();
        settingsSection = section;
        settingsOpen = true;
    }

    // Through the page, which may have something to undo first.
    function closeSettings(): void {
        if (settingsOpen) pageInput("close", 0);
    }

    // True if the settings page takes it.
    function toPage(name: string, step: int): bool {
        if (!settingsOpen) return false;
        // Which may close the page.
        pageInput(name, step);
        return true;
    }

    // What the keys do, one function each, for a controller to call as well.
    // They work at rest too.
    function left(): void {
        if (!toPage("left", 0)) select(selected - 1);
    }

    function right(): void {
        if (!toPage("right", 0)) select(selected + 1);
    }

    // In the search field: along the results, so that nothing typed is lost.
    function up(): void {
        if (toPage("up", 0)) return;
        if (searching) left();
        else nextCategory(-1);
    }

    function down(): void {
        if (toPage("down", 0)) return;
        if (searching) right();
        else nextCategory(1);
    }

    function first(): void {
        if (!toPage("first", 0)) select(0);
    }

    function last(): void {
        if (!toPage("last", 0)) select(entries.length - 1);
    }

    function page(step: int): void {
        if (!toPage("page", step)) select(selected + step * pageSize);
    }

    // Enter: leaves the search field and keeps the results, or plays.
    function accept(): void {
        if (toPage("accept", 0)) return;
        if (searching) searching = false;
        else activate(selected);
    }

    // Escape: closes one thing at a time, navigation mode last.
    function back(): void {
        if (toPage("back", 0)) return;
        if (searching) closeSearch();
        else if (detailsOpen) detailsOpen = false;
        else if (search !== "") setSearch("");
        else endNav("escape");
    }

    // The field needs the keyboard, so this turns navigation mode on.
    function openSearch(): void {
        if (settingsOpen || putAway) return;
        startNav();
        searching = true;
    }

    function closeSearch(): void {
        searching = false;
        setSearch("");
    }

    // On the page: puts the focused setting back to its default.
    function toggleDetails(): void {
        if (!toPage("reset", 0)) detailsOpen = !detailsOpen && entries.length > 0;
    }

    function favorite(): void {
        if (settingsOpen || entries.length === 0) return;
        acted("favorite");
        toggleFavorite(entries[selected].id);
    }

    // Moves the selected game in Favorites; elsewhere it is left or right.
    function reorder(step: int): void {
        if (settingsOpen) return;
        if (category === "favorites" && search === "") move(selectedId, step);
        else select(selected + step);
    }

    // Hides the selected game, or brings it back if it is a hidden one.
    function hide(): void {
        const game = entries[selected];
        if (game === undefined || settingsOpen) return;
        acted("hide");
        const id = game.id;
        const hidden = game.hidden;
        setHidden(id, !hidden);
        if (hidden) return;
        // The newer message.
        forgetFailure();
        undoable = undoable.concat(id);
        forgetting.restart();
    }

    function undoHide(): void {
        if (undoable.length === 0 || settingsOpen) return;
        const id = undoable[undoable.length - 1];
        undoable = undoable.slice(0, -1);
        forgetting.restart();
        setHidden(id, false);
        const index = entries.findIndex(game => game.id === id);
        if (index >= 0) select(index);
    }

    function forgetHidden(): void {
        undoable = [];
    }

    // Nothing is recorded for it, and the game keeps its place.
    function couldNotStart(id: string, reason: string): void {
        // Anew, with all of its time.
        forgetFailure();
        failedReason = reason;
        failedTitle = launcher.printable(byId.get(id)?.title ?? "").trim() || launcher.printable(id);
    }

    function forgetFailure(): void {
        failedTitle = "";
        failedReason = "";
    }

    function sourceName(source: string): string {
        if (source === "") return "Unknown";
        return sourceNames.hasOwnProperty(source) ? sourceNames[source] : source[0].toUpperCase() + source.slice(1);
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
        searching = false;
        search = "";
        category = key;
        viewChanged();
    }

    function nextCategory(step: int): void {
        if (toPage("section", step)) return;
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
        const game = !hidden && isHidden(id) ? byId.get(id) : undefined;
        userState.setHidden(id, hidden);
        if (game !== undefined && !(game.cover && game.hero && game.logo)) artWanted();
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
        // Further off than a launch lasts means that the clock was set back.
        const left = holdUntil - Date.now();
        if (held.size === 0 || (!force && left > 0 && left <= launcher.wait)) return false;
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
                name: sourceName(name),
                count: sources.get(name)
            });
        if (JSON.stringify(found) !== JSON.stringify(categories)) categories = found;
        if (category === "hidden" ? gone.length === 0 : !found.some(other => other.key === category))
            category = "all";
        if (undoable.some(id => !hidden.has(id))) undoable = undoable.filter(id => hidden.has(id));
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
        if (list.length === 0) detailsOpen = false;
        changed();
    }

    QtObject {
        id: entryState

        property bool active: false
        // Which field, and whether it is shown as dots and cannot be copied.
        property string field
        property bool masked
        property string text
        property string preedit
        property int cursor
        property int selectionStart
        property int selectionEnd
        // Counts fields begun and ended, so that the keys are aimed anew also
        // when one field follows another.
        property int round
    }

    function beginEntry(field: string, text: string, masked: bool): void {
        clearEntry();
        entryState.field = field;
        entryState.masked = masked;
        entryState.text = text;
        // At the end, until the key surface says otherwise.
        entryState.cursor = text.length;
        entryState.selectionStart = text.length;
        entryState.selectionEnd = text.length;
        entryState.active = true;
        entryState.round++;
    }

    // Forgets what was typed.
    function endEntry(): void {
        if (!entryState.active) return;
        clearEntry();
        entryState.round++;
    }

    function clearEntry(): void {
        entryState.active = false;
        entryState.field = "";
        entryState.masked = false;
        entryState.text = "";
        entryState.preedit = "";
        entryState.cursor = 0;
        entryState.selectionStart = 0;
        entryState.selectionEnd = 0;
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
        onFailed: (id, reason) => root.couldNotStart(id, reason)
        onLaunchingIdChanged: if (launchingId === "") root.endSearch()
    }

    // How long hiding can be undone here; the variable is for the tests.
    Timer {
        id: forgetting
        interval: Number(Quickshell.env("GAMESNACK_UNDO_MS")) || 20000
        onTriggered: root.forgetHidden()
    }

    // How long the message of a failed start stays; the variable is for the
    // tests. The time does not run while the settings page lies over it, or
    // while GameSnack is put away.
    Timer {
        interval: Number(Quickshell.env("GAMESNACK_NOTICE_MS")) || 10000
        running: root.failedTitle !== "" && !root.settingsOpen && !root.putAway
        onTriggered: root.forgetFailure()
    }
}
