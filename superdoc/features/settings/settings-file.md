# Settings file - `settings.json`, its rules and its one writer

`${XDG_CONFIG_HOME:-~/.config}/gamesnack/settings.json` holds the user's preferences. The file and every key in it are optional. The shell reads it; `backend/settings.sh` is its only writer.

## How it works

- **Read side:** `shell/Settings.qml` watches the file, parses it in `apply` and takes the values over in `adopt`. A bad value costs only its own key (`valid`), and the log names the key, never the value. A file that is not a JSON object gives all defaults.
- `onlineArtwork` fails closed: a missing key means on, and any present value other than `true` means off. *Why:* a slip in the file must not send what was meant to be switched off.
- `design` is `""` until the file has been read. *Why:* so that nothing of one design is made before the right one is known.
- **Write side:** `Settings.change(patch)` queues a patch and runs `backend/settings.sh --json set`. Patches that arrive within 100 ms, or while a write runs, go out as one (`join`), so one refusal drops the whole batch. Then `saved` or `failed` follows.
- The patch goes on stdin. *Why:* it may hold the SteamGridDB key, which must never be in an argument list. Do not pass it as an argument, log it or echo it.
- `backend/settings.sh:do_set` merges: `null` removes a key; `sources` and `buttons` merge per entry; unknown keys in the file stay. It locks the directory, replaces the file atomically (0600) and writes through a symlink. A file that is not valid is never overwritten; `keep_corrupt` copies it aside.
- Do not write the file from anywhere else, because the lock, the validation and the mode are all in `settings.sh`. `backend/scan.sh` (`sources`) and `backend/artwork.sh` (key, `onlineArtwork`) only read it.
- **The rules exist twice**, in `shell/Settings.qml` and in the `schema` jq of `backend/settings.sh`. IPC `gamesnack-settings rules()` (`shell/shell.qml`) prints the QML side; `tests/shell/settings.test.sh` compares it with `settings.sh --json defaults`.
- Values reach the drawing code through `Binding`s on `Theme` in `shell/shell.qml`; other components get them passed in there.

## Options

| Key | Default | Allowed |
| --- | --- | --- |
| `output` | `"DP-2"` | non-empty string, see [Monitor choice](monitor-choice.md) |
| `autoNavigation` | `true` | boolean |
| `onlineArtwork` | `true` | boolean |
| `steamGridDbKey` | none | up to 200 of letters, digits, `._~+/=-`; `""` removes it |
| `design` | `"dms"` | `dms`, `classic`, `modern` |
| `light` | `"circle"` | `circle`, `glow`, `still`; `pulse`, `breathe` read as `glow` |
| `cardPosition` | `"bottom"` | `bottom`, `top` |
| `cardSize` | `1` | 0.7 to 1.5 |
| `selectedSize` | follows `cardSize` | 0.7 to 1.5 |
| `outline` | `1` | 0 to 2 |
| `backdrop` | `0.5` | 0 to 1 |
| `animations` | `true` | boolean |
| `sources` | all on | `{"<launcher>": false}` |
| `buttons` | see [Controller remap](controller-remap.md) | `{"<button>": "<action>"}` |

The default `output` is a fixed connector name; no reason for it is recorded. What each value looks like: [docs/settings.md](../../../docs/settings.md), [docs/layer.md](../../../docs/layer.md#settings-settingsjson).

## Recipe: add a setting

1. `shell/Settings.qml`: the `defaults` map, a property, a `case` in `valid`, a line in `adopt`. A new list of allowed values or a range is a property too. A new map-like key also needs the special cases in `change` and `join`. Name the property as the key, because `SettingsPage.value` reads `prefs[key]`.
2. `backend/settings.sh`: the key table in the head comment, `defaults` and `valid` in `schema`, and a message in `merge`'s `expected` (without one it says "must be true or false"). A new list or range goes into `schema` and `do_defaults`. A map-like key also needs cases in `acceptable`, `entry_default` and `put` of `merge`.
3. `shell/shell.qml`: the `get()` IPC (tests read it), `rules()` if there is a new list, and a `Binding` or property that hands the value to its user. A visual value also needs the property in `shell/ui/Theme.qml`.
4. A new list also goes into the jq filter of the rules comparison in `tests/shell/settings.test.sh`.
5. A row on the page ([Settings page](settings-page.md)) and its name in `shell/ui/SettingsPage.qml:names`, which the "not understood" banner uses.
6. A bash reader, if the backend needs the value.
7. Tests `tests/backend/settings.test.sh` and `tests/shell/settings.test.sh` (its expected defaults), and the tables in `docs/settings.md` and `docs/layer.md`.

A new design needs more places, see [Design system](../designs/design-system.md).

## Related links

- [Settings page](settings-page.md)
- [Design system](../designs/design-system.md)
- [Monitor choice](monitor-choice.md)
