# User state - state.json

`${XDG_DATA_HOME:-~/.local/share}/gamesnack/state.json` holds what the user chose and did. The settings are elsewhere, see [settings file](../settings/settings-file.md).

## How it works

`shell/UserState.qml` is the only writer. (It is not named `State` because QtQuick has one.) `backend/artwork.sh` only reads `hidden`.

| Key | Content | Written by |
| --- | --- | --- |
| `version` | `1` | every change (`change`) |
| `favorites` | game ids | `setFavorite` |
| `hidden` | ids of games the user hid | `setHidden` |
| `order` | own order of Favorites | `setOrder` |
| `history` | `{id: {last, count}}`, seconds since 1970 | `recordLaunch` |
| `putAway` | `true` while [put away](put-away.md) | `setPutAway` |

- `shell/UserState.qml:change` replaces the whole `document` and emits `edited`; `Session` then rebuilds the list. Keys it does not know are carried along, so a newer version's data survives. Wrongly typed parts are ignored with a log line.
- Ids not in the library stay: a drive may just be away.
- `history` keeps the 500 latest games (`historyLimit`); `recordLaunch` refuses `__proto__`.
- The first change is written at once, later ones within 200 ms together. *Why:* SIGTERM ends Quickshell with no chance to write later.
- `shell/UserState.qml:write` reloads the file before writing. *Why:* a file nobody has read must not be overwritten. Do not write it from anywhere else.
- New file mode 0600, directory 0700.
- Not a JSON object: renamed to `state.json.corrupt-<time>`, three kept (`moveAside`). Unreadable or unwritable: changes stay in memory (`blocked`, `failed`).
- Outside changes are read after 300 ms unless unsaved changes exist. Two sessions sharing the file: last writer wins.
- `ready` gates the first surface, so a put-away GameSnack never flashes the shelf.
- A new key: add a property reading `document`, a setter through `change`, a type check in `adopt` if it is a list or object, and a row here.

Tests: `tests/shell/state.test.sh`.

## Related links

- [Categories and search](categories-and-search.md)
- [Put away](put-away.md)
- [Online artwork](../library/online-artwork.md)
- [layer.md: State](../../../docs/layer.md#state-statejson) (the table of failure cases)
- [library.md: Files](../../../docs/library.md#files)
