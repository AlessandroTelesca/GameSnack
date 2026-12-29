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
    required property Hotkeys hotkeys
    // How far GameSnack has gone out to the right, from 0 to 1.
    required property real slide
    // GameSnack has been brought back and this surface is new: it says when it
    // has drawn, so that it can come in.
    required property bool arriving
    signal drawn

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
    // With the settings page open it is the page alone. While GameSnack is away
    // or on its way it takes nothing, and the regions are made anew in place.
    mask: Region {
        regions: hitRegions.instances
    }

    Variants {
        id: hitRegions
        model: window.slide > 0 || window.session.putAway ? []
            : settingsPage.item ? [settingsPage.item.panel] : shelf.hitItems

        Region {
            required property Item modelData
            item: modelData
        }
    }

    Item {
        // Must stay at the window origin, as must what fills it, see the mask.
        anchors.fill: parent

        // All that is drawn, which goes out to the right and comes back.
        Item {
            x: Math.round(window.slide * width)
            width: parent.width
            height: parent.height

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
                    hotkeys: window.hotkeys
                    controller: window.controller
                    rowEdge: shelf.pageEdge
                }
            }
        }

        // A pointer that moves has the last word over the pad. Where it rests,
        // events come as well, when something moves under it.
        HoverHandler {
            property point at
            // It has come back to the window, which is a movement wherever it is.
            onHoveredChanged: if (hovered) Theme.style.pointerMovedAt = Date.now()
            onPointChanged: {
                if (!hovered) return;
                const position = point.position;
                if (position.x !== at.x || position.y !== at.y) {
                    window.session.padActive = false;
                    Theme.style.pointerMovedAt = Date.now();
                }
                at = position;
            }
        }
    }

    Connections {
        target: window.contentItem.Window.window
        enabled: window.arriving
        function onFrameSwapped(): void {
            window.drawn();
        }
    }

    // For the tests: the designs and accents it has been drawn with since it was
    // made, one after another. At the start there must be but one.
    readonly property string look: Theme.design + " " + String(Theme.accent)
    property var looks: []
    function noteLook(): void {
        if (Quickshell.env("GAMESNACK_DEBUG") === "1" && looks[looks.length - 1] !== look) looks = looks.concat(look);
    }
    onLookChanged: noteLook()
    Component.onCompleted: noteLook()

    // For the tests, which learn from it where things are.
    IpcHandler {
        enabled: Quickshell.env("GAMESNACK_DEBUG") === "1"
        target: "gamesnack-debug"

        function report(): string {
            return shelf.report();
        }

        function looks(): string {
            return JSON.stringify(window.looks);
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

        // The lights of the design "modern".
        function lights(): string {
            return JSON.stringify({ running: Theme.style.lightsRunning, count: Theme.style.lightsStarted,
                started: Theme.style.lit });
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
