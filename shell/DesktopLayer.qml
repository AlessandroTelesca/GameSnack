import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "ui"

// The visible surface and its input region. What is drawn lives in Shelf, and
// the keyboard in KeyGrabber: this surface never takes it.
PanelWindow {
    id: window

    required property Session session
    required property Controller controller
    required property Settings settings
    required property MonitorTrial trial
    required property OwnGames own

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    // Reserves nothing, but stays clear of what bars reserve.
    exclusiveZone: 0
    color: "transparent"

    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "gamesnack"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // Input reaches only the hit items; everything else clicks through. A Region
    // follows its item's own x, y, width and height, not those of its parents.
    // With the settings page open it is the page alone.
    mask: Region {
        regions: hitRegions.instances
    }

    Variants {
        id: hitRegions
        model: settingsPage.item ? [settingsPage.item.panel] : shelf.hitItems

        Region {
            required property Item modelData
            item: modelData
        }
    }

    Item {
        // Must stay at the window origin, as must what fills it, see the mask.
        anchors.fill: parent

        Shelf {
            id: shelf
            anchors.fill: parent
            session: window.session
            buttons: window.settings.buttons
        }

        // Nothing of the settings page exists while it is closed.
        Loader {
            id: settingsPage
            anchors.fill: parent
            active: window.session.settingsOpen
            sourceComponent: SettingsPage {
                session: window.session
                prefs: window.settings
                trial: window.trial
                own: window.own
                controller: window.controller
                rowTop: shelf.rowTop
            }
        }

        // A pointer that moves has the last word over the pad. Where it rests,
        // events come as well, when something moves under it.
        HoverHandler {
            property point at
            onPointChanged: {
                if (!hovered) return;
                const position = point.position;
                if (position.x !== at.x || position.y !== at.y) window.session.padActive = false;
                at = position;
            }
        }
    }

    // For the tests, which learn from it where things are.
    IpcHandler {
        enabled: Quickshell.env("GAMESNACK_DEBUG") === "1"
        target: "gamesnack-debug"

        function report(): string {
            return shelf.report();
        }

        function select(index: int): void {
            window.session.select(index);
        }

        // The settings page, "null" while it is closed. Never the key.
        function page(): string {
            return JSON.stringify(settingsPage.item ? settingsPage.item.report() : null);
        }

        function view(): string {
            const session = window.session;
            return JSON.stringify({
                category: session.category, categories: session.categories, search: session.search,
                ids: session.entries.map(game => game.id), selected: session.selected,
                selectedId: session.selectedId, favorites: session.favorites,
                hidden: session.hiddenGames.map(game => game.id)
            });
        }

        // The entry of the selected game.
        function game(): string {
            const entry = window.session.entries[window.session.selected];
            return JSON.stringify(entry ? Object.assign({}, entry, { base: undefined }) : null);
        }

        function setCategory(key: string): void {
            window.session.setCategory(key);
        }

        function nextCategory(step: int): void {
            window.session.nextCategory(step);
        }

        function setSearch(text: string): void {
            window.session.setSearch(text);
        }

        function toggleFavorite(id: string): void {
            window.session.toggleFavorite(id);
        }

        function setHidden(id: string, hidden: bool): void {
            window.session.setHidden(id, hidden);
        }

        function move(id: string, step: int): void {
            window.session.move(id, step);
        }

        function pad(): string {
            const pad = window.controller;
            return JSON.stringify({
                running: pad.running, ready: pad.ready, gate: pad.gate, mayAct: pad.mayAct,
                keyboard: pad.keyboard, seen: pad.seen, failures: pad.failures, capturing: pad.capturing,
                unavailable: pad.unavailable, count: window.session.padCount,
                active: window.session.padActive
            });
        }

        // What is open, beside the view.
        function ui(): string {
            const session = window.session;
            return JSON.stringify({
                nav: session.navActive, searching: session.searching, search: session.search,
                cursor: session.cursor, details: session.detailsOpen, undoable: session.undoable,
                launching: session.launchingId, category: session.category, selectedId: session.selectedId,
                pageSize: session.pageSize, settings: session.settingsOpen
            });
        }
    }
}
