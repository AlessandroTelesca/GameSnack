import QtQuick

// What the settings page shows: a section, or a sub-page opened from a row. It
// says which rows there are and what each is; SettingsRow draws them.
//
// A row is one of
//   {kind: "switch", label, detail, on, set(on)}
//   {kind: "slider", label, detail, value, from, to, step, text, set(value)}
//   {kind: "button", label, detail, mark, action, activate()}
//   {kind: "field"}       the text field, see PaneKey
//   {kind: "note", text}  never focused; its id starts with "note:"
// "enabled: false" greys it out, and "reset()", if there, puts its setting back
// to the default.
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
}
