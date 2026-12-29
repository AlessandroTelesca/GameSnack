import QtQuick

// What the settings page shows: a section, or a sub-page opened from a row. It
// says which rows there are and what each is; SettingsRow draws them.
//
// A row is one of
//   {kind: "switch", label, detail, on, set(on)}
//   {kind: "choice", label, detail, value, options: [{value, label}], set(value)}
//   {kind: "slider", label, detail, value, from, to, step, text, set(value)}
//   {kind: "button", label, detail, mark, action, activate()}
//     with "reset" under another name in "resetLabel", and "resetShown" for it
//     to be there without the focus
//   {kind: "field", label, detail, value, placeholder, store(text), activate()}
//   {kind: "note", text}  never focused; its id starts with "note:"
// "enabled: false" greys it out, and "reset()", if there, puts its setting back
// to the default. "warning" draws the detail or note as a warning, with a sign
// before it and a field's border to match, "lit" a row which waits for
// something, "strong" a note like a label, "name" says that the label is a name
// which may be cut, "elide" the same of the detail.
//
// A field with "store" is typed into while it has the focus, starting with
// "value"; "store" gets the text at every change, and Enter calls "activate",
// for which "verb" is the word in the hints. Without "store" the pane runs the
// entry itself, see PaneKey, whose "masked" field is drawn as dots.
QtObject {
    // The SettingsPage, for its session and prefs and to open sub-pages.
    required property var page
    property string key
    property string title
    // Beside the title of a section in the tabs.
    property string note
    // The rows in order. Ids must stay what they are while a row lasts.
    property var ids: []
    // The row which has the focus at first, "" for the first one.
    property string start

    function row(id: string): var {
        return null;
    }

    // Of a sub-page.
    function opened(): void {}
    function closed(): void {}

    // It waits for something, which "cancel()" ends, as Escape and moving on do:
    // a button of the pad, or keys.
    property bool waiting: false
    property bool waitsForKey: false
    function cancel(): void {}

    // Of a change of the own games which it has started, see SettingsPage.expect().
    function done(reply: var): void {}
    function broke(message: string): void {}
}
