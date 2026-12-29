# Online artwork - missing pictures from SteamGridDB

`backend/artwork.sh` downloads covers, heroes and logos for games which have none. It needs the
user's own API key, and is the only part of the library that uses the network.

## How it works

Two separate commands:

- `artwork.sh apply` fills empty art fields from the store. No network, no key needed. Every [scan](scanning.md) runs it.
- `artwork.sh fetch` downloads. `shell/ArtFetch.qml` runs it after a successful scan.

### Privacy contract

**Nothing is sent** if:

- there is no `steamGridDbKey`, or it is not a well-formed key;
- `onlineArtwork` is present and is anything but `true` (*Why:* fails closed, a slip must not send what was meant to be off);
- `settings.json` is missing, unreadable or not one JSON object;
- `state.json` is there but cannot be read or parsed (exit 65).

**Hidden games** (ids in `hidden` of `state.json`): nothing is sent about them (commit `5aaf2e6`). The ids are read again before every request, image downloads and redirects included. Art already there stays in use. A missing or empty `state.json`, or a `hidden` that is not an array, means nothing is hidden. Hiding is by id: the same title listed under another id is not covered.

The key and `onlineArtwork` are read only at the start of a run. Switching off or removing the key stops the shell's fetch (`shell/ArtFetch.qml`), not one started by hand, and a changed key applies to the next run.

**What is sent**, for each game that is not hidden and lacks art:

| To | Content |
| --- | --- |
| `www.steamgriddb.com/api/v2` | the key (`Authorization` header); for `steam:` ids the appid; for all others the title (cleaned, edition suffix removed) as a search, then SteamGridDB's own game id; fixed filters (size, style, type) |
| `cdn*.steamgriddb.com` | the image request, without the key |

User-Agent is `gamesnack`. As with any request, the server sees the IP address.

**Do not break these:**

- Keep `set +x` at the top, because tracing would print the key.
- The key goes to `curl` on stdin (`--config -`), never on a command line, and only for API URLs. `-q` must stay first, to keep `~/.curlrc` out. `SSLKEYLOGFILE` is unset.
- Redirects are never followed by `curl`; `backend/artwork.sh:download` checks each hop against `cdn_url`.
- Do not print `jq` errors about `settings.json`, because they could quote the key.
- Every request goes through `backend/artwork.sh:request`, which does the hidden check and pacing.

### Store and pacing

- Store: `~/.local/share/gamesnack/artwork/steamgriddb/`, files `SHA256(id)-kind.ext` and `index.json` with an outcome per kind. A changed title discards the old results of a non-Steam game.
- A title match needs one result of that name, or one verified one among several (`backend/artwork.sh:search_match`).
- Retried: not found after 30 days, rejected image after 1 day, errors next run. Never tried games come first, then those tried longest ago; recently played breaks ties.
- A run does at most 50 games and starts none after 600 s; 500 ms between requests. A long `Retry-After` is stored as `notBefore` (at most 1 h).
- `shell/ArtFetch.qml:due`: at most hourly, sooner for new games, changed settings, or games left if the run downloaded or ruled out something (after 60 s). `shownAgain` makes it due when a hidden game is shown and lacks art (`shell/Session.qml:setHidden`).
- `shell/ArtFetch.qml:waiting` and `due` clamp their waits, because the clock may be set back (commit `9822c66`).
- Exit 69: not before 30 min. Exit 77 (key rejected): not until the settings change.
- The child runs under `setpriv --pdeathsig` and is stopped when fetching is switched off.

## Using it

Settings page, "Online pictures", or `steamGridDbKey` in `settings.json`. By hand:
`backend/artwork.sh fetch`, then `gamesnack refresh`.

## Options

`steamGridDbKey` (default empty), `onlineArtwork` (default `true`). The environment variables for tests are in the head of the script.

Tests: `tests/artwork/{apply,fetch,hidden,off,key,errors,signals}.test.sh`, `tests/shell/artfetch.test.sh`.

## Related links

- [Categories and search](../shelf/categories-and-search.md) (hiding), [user state](../shelf/user-state.md)
- [Settings file](../settings/settings-file.md)
- [docs/library.md: online artwork](../../../docs/library.md#online-artwork), [docs/layer.md: art fetch](../../../docs/layer.md#art-fetch)
