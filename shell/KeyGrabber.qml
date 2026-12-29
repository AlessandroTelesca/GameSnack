import QtQuick
import Quickshell
import Quickshell.Wayland

// Holds the keyboard during navigation mode, and exists only then. It is a
// surface of its own as on-demand focus is given to a newly mapped surface, and
// remapping the cards would make them blink. What the keys do is in Session; the
// search field is shown by the shelf, and the text fields of the settings page
// by the page.
//
// Automatic mode asks for what the compositor's adapter says (Adapter.autoFocus,
// see Niri.qml). Where the keys do not come back to it by themselves, it is
// mapped anew for them (KeyReturn.qml).
PanelWindow {
    id: window

    required property Session session
    required property bool automatic
    required property int autoFocus
    // The compositor gives the keys back by itself (Adapter.keysComeBack).
    required property bool keysComeBack
    // The navigation session this surface was made for.
    property int round: -1
    property bool hadFocus: false
    readonly property bool focused: keys.focused

    // The keys are lost or never came: not a way out that the user chose.
    signal dropped(reason: string)

    function drop(reason: string): void {
        if (round === session.navRound) dropped(reason);
    }

    // A click on a control of the shelf takes an on-demand keyboard away. A newly
    // mapped surface gets it back.
    function reclaim(): void {
        if ((automatic && keysComeBack) || !session.navActive || round !== session.navRound) return;
        remap();
    }

    function remap(): void {
        hadFocus = false;
        visible = false;
        visible = true;
    }

    // The press which took the keyboard may reach its control only after Qt has
    // seen the keyboard go: QtWayland holds back a press which it reads within
    // 100 us of the motion before it, as when the pointer moves and presses at
    // once, or the shell was busy. So the loss is judged once that press has had
    // the chance to take the keyboard back.
    Timer {
        id: loss
        interval: 100
        onTriggered: if (window.hadFocus && !keys.focused && !window.automatic) window.drop("focus lost")
    }

    // Gives the keys to a text field of the settings page, the search field or
    // the commands.
    function aim(): void {
        const entry = session.entry;
        if (entry.active) {
            const box = entry.masked ? typing : plain;
            // Nothing typed into the other one stays behind.
            (entry.masked ? plain : typing).text = "";
            // Read before the box is filled, which reports a cursor of its own.
            const at = entry.cursor, from = entry.selectionStart, to = entry.selectionEnd;
            box.text = entry.text;
            // Where it was: this may be a surface made anew, after the keyboard
            // was away.
            if (from < to) box.select(at === from ? to : from, at);
            else box.cursorPosition = at;
            box.forceActiveFocus();
            reportEntry(box);
            return;
        }
        // Nothing typed stays behind.
        typing.text = "";
        plain.text = "";
        if (!session.searching || session.settingsOpen) {
            commands.forceActiveFocus();
            return;
        }
        field.text = session.search;
        field.cursorPosition = field.length;
        field.forceActiveFocus();
        report();
    }

    function report(): void {
        session.cursor = field.cursorPosition;
        session.selectionStart = field.selectionStart;
        session.selectionEnd = field.selectionEnd;
    }

    // Of the box which takes what is typed; the other one says nothing.
    function reportEntry(box: var): void {
        const entry = session.entry;
        if (!entry.active || entry.masked !== (box === typing)) return;
        entry.cursor = box.cursorPosition;
        entry.selectionStart = box.selectionStart;
        entry.selectionEnd = box.selectionEnd;
    }

    // Ctrl+, opens the settings page and closes it.
    function settingsChord(event: var): bool {
        if (event.key !== Qt.Key_Comma || !(event.modifiers & Qt.ControlModifier)
                || (event.modifiers & (Qt.AltModifier | Qt.MetaModifier)))
            return false;
        if (!event.isAutoRepeat) {
            if (session.settingsOpen) session.closeSettings();
            else session.openSettings("");
        }
        return true;
    }

    // Keys of the settings page which mean the same with and without one of its
    // text fields. True if it was one.
    function pageCommon(event: var): bool {
        switch (event.key) {
        case Qt.Key_Tab:
            // Some keymaps send no Backtab for Shift+Tab.
            if (event.modifiers & Qt.ShiftModifier) session.up();
            else session.down();
            return true;
        case Qt.Key_Backtab:
            session.up();
            return true;
        }
        return settingsChord(event) || common(event);
    }

    // All keys of the settings page without a text field.
    function pageCommand(event: var): bool {
        if (pageCommon(event)) return true;
        switch (event.key) {
        case Qt.Key_Left:
            session.left();
            break;
        case Qt.Key_Right:
            session.right();
            break;
        case Qt.Key_Home:
            session.first();
            break;
        case Qt.Key_End:
            session.last();
            break;
        case Qt.Key_Delete:
        case Qt.Key_Backspace:
            if (!event.isAutoRepeat) session.pageInput("reset", 0);
            break;
        }
        return true;
    }

    // Keys which mean the same with and without the field. True if it was one.
    function common(event: var): bool {
        const once = !event.isAutoRepeat;
        switch (event.key) {
        case Qt.Key_Up:
            session.up();
            return true;
        case Qt.Key_Down:
            session.down();
            return true;
        case Qt.Key_PageUp:
            session.page(-1);
            return true;
        case Qt.Key_PageDown:
            session.page(1);
            return true;
        // A held key must not go on to what comes after: to leaving the mode, or
        // to a launch.
        case Qt.Key_Escape:
            if (once) session.back();
            return true;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (once) session.accept();
            return true;
        }
        return false;
    }

    // A combination for the settings page: every key, but for plain Escape,
    // which gives up, and those which are only held with another.
    function capture(event: var): bool {
        if (event.key === Qt.Key_Escape && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
            if (!event.isAutoRepeat) session.back();
            return true;
        }
        if (!event.isAutoRepeat && !modifierKeys.includes(event.key))
            session.keyTaken(event.key, event.nativeScanCode, event.modifiers);
        return true;
    }

    readonly property var modifierKeys: [Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_AltGr, Qt.Key_Meta,
        Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_Hyper_L, Qt.Key_Hyper_R, Qt.Key_CapsLock, Qt.Key_NumLock]

    function command(event: var): bool {
        if (session.keyWanted) return capture(event);
        if (session.settingsOpen) return pageCommand(event);
        if (common(event) || settingsChord(event)) return true;
        const once = !event.isAutoRepeat;
        const shift = event.modifiers & Qt.ShiftModifier;
        switch (event.key) {
        case Qt.Key_Left:
            if (shift) session.reorder(-1);
            else session.left();
            return true;
        case Qt.Key_Right:
            if (shift) session.reorder(1);
            else session.right();
            return true;
        case Qt.Key_Home:
            session.first();
            return true;
        case Qt.Key_End:
            session.last();
            return true;
        }
        if (event.modifiers & (Qt.AltModifier | Qt.MetaModifier)) return false;
        if (event.modifiers & Qt.ControlModifier) {
            switch (event.key) {
            case Qt.Key_F:
                if (once) session.openSearch();
                return true;
            case Qt.Key_Z:
                if (once) session.undoHide();
                return true;
            }
            return false;
        }
        // By what is typed, as "/" is shifted on many layouts.
        if (event.text === "/" || event.key === Qt.Key_Slash) {
            if (once) session.openSearch();
            return true;
        }
        switch (event.key) {
        case Qt.Key_F:
            if (once) session.favorite();
            return true;
        case Qt.Key_I:
            if (once) session.toggleDetails();
            return true;
        case Qt.Key_S:
            if (once) session.openSettings("");
            return true;
        // Only with the facts of the game in sight.
        case Qt.Key_H:
            if (once && session.detailsOpen) session.hide();
            return true;
        case Qt.Key_U:
            if (once) session.undoHide();
            return true;
        }
        return false;
    }

    anchors {
        top: true
        left: true
    }
    implicitWidth: 1
    implicitHeight: 1
    exclusiveZone: 0
    color: "transparent"
    // An empty input region: the pointer goes through.
    mask: Region {}

    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "gamesnack-keys"
    WlrLayershell.keyboardFocus: automatic ? autoFocus : WlrKeyboardFocus.OnDemand

    Component.onCompleted: {
        round = session.navRound;
        aim();
    }

    Connections {
        target: window.session

        function onSearchingChanged(): void {
            window.aim();
        }

        function onSearchChanged(): void {
            if (field.text !== window.session.search) field.text = window.session.search;
        }

        function onSettingsOpenChanged(): void {
            window.aim();
        }

        function onKeysTaken(): void {
            window.reclaim();
        }
    }

    Connections {
        target: window.session.entry

        function onRoundChanged(): void {
            window.aim();
        }
    }

    Item {
        id: keys

        // The compositor takes the focus away when the user focuses or opens a window,
        // clicks elsewhere or changes output or workspace.
        readonly property bool focused: Window.active
        onFocusedChanged: {
            if (focused) {
                window.hadFocus = true;
                console.info("gamesnack: nav has the keyboard");
            } else if (window.hadFocus && !window.automatic) {
                loss.restart();
            }
        }

        Item {
            id: commands
            focus: true
            Keys.onPressed: event => {
                window.session.padActive = false;
                event.accepted = window.round === window.session.navRound && window.command(event);
            }
        }

        // Never seen: it takes what is typed, with dead keys, compose and input
        // methods, and the shelf shows it.
        TextInput {
            id: field
            opacity: 0
            maximumLength: 80
            // A blinking cursor would draw frames for nobody.
            onCursorVisibleChanged: if (cursorVisible) cursorVisible = false
            onTextEdited: {
                window.session.padActive = false;
                window.session.setSearch(text);
            }
            onPreeditTextChanged: window.session.preedit = preeditText
            onCursorPositionChanged: window.report()
            onSelectionStartChanged: window.report()
            onSelectionEndChanged: window.report()

            Keys.priority: Keys.BeforeItem
            Keys.onPressed: event => {
                window.session.padActive = false;
                // Tab would be typed.
                event.accepted = window.round === window.session.navRound
                    && (window.common(event) || window.settingsChord(event) || event.key === Qt.Key_Tab);
            }
        }

        // For the field of the settings page which holds a key: it is drawn
        // there, as dots, and cannot be copied out of here.
        TextInput {
            id: typing
            opacity: 0
            echoMode: TextInput.Password
            inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
            // Longer than a key may be, so that one which is too long is seen
            // to be, rather than cut.
            maximumLength: 512
            onCursorVisibleChanged: if (cursorVisible) cursorVisible = false
            // Also after a paste.
            onTextChanged: {
                const entry = window.session.entry;
                if (entry.active && entry.masked) entry.text = text;
            }
            onTextEdited: window.session.padActive = false
            onCursorPositionChanged: window.reportEntry(typing)
            onSelectionStartChanged: window.reportEntry(typing)
            onSelectionEndChanged: window.reportEntry(typing)

            Keys.priority: Keys.BeforeItem
            Keys.onPressed: event => {
                window.session.padActive = false;
                event.accepted = window.round === window.session.navRound && window.pageCommon(event);
            }
        }

        // For the other fields of the settings page, one at a time, with the
        // selection and the clipboard of any text field.
        TextInput {
            id: plain
            opacity: 0
            inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
            // A command may be long, and one cut short would be saved cut.
            maximumLength: 100000
            onCursorVisibleChanged: if (cursorVisible) cursorVisible = false
            onTextChanged: {
                const entry = window.session.entry;
                if (entry.active && !entry.masked) entry.text = text;
            }
            onTextEdited: window.session.padActive = false
            onPreeditTextChanged: {
                if (!window.session.entry.masked) window.session.entry.preedit = preeditText;
            }
            onCursorPositionChanged: window.reportEntry(plain)
            onSelectionStartChanged: window.reportEntry(plain)
            onSelectionEndChanged: window.reportEntry(plain)

            Keys.priority: Keys.BeforeItem
            Keys.onPressed: event => {
                window.session.padActive = false;
                event.accepted = window.round === window.session.navRound && window.pageCommon(event);
            }
        }
    }

    // Better no navigation mode than one with dead keys.
    Timer {
        interval: 1000
        running: !window.hadFocus && !window.automatic
        onTriggered: {
            console.warn("gamesnack: nav: no keyboard focus (fullscreen window or overview?), leaving navigation mode");
            window.drop("no focus");
        }
    }
}
