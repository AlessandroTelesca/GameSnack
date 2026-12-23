# games.json: manual games and art overrides. Only manual.sh writes it; the
# manual adapter and scan.sh read it through these functions.
#   {"version": 1,
#    "games": [{"id": "manual:...", "title": "", "command": ["argv", ...],
#               "cover": "", "hero": "", "logo": ""}],
#    "art": {"steam:730": {"cover": "/path", "hero": "/path", "logo": "/path"}}}
# shellcheck shell=bash
# shellcheck disable=SC2034  # used by the scripts that source this

games_dir=${XDG_DATA_HOME-}
[[ $games_dir == /* ]] || games_dir=${HOME-}/.local/share
games_dir=$games_dir/gamesnack
games_file=$games_dir/games.json
games_art=$games_dir/artwork/manual

# games_read FILE: prints the content with the optional keys filled in. Fails if
# it is not a games.json.
games_read() {
    jq -n '
        def texts: type == "object" and all(.[]; type == "string");
        def game:
          type == "object"
          and (.id | type == "string" and startswith("manual:") and length > 7)
          and (.title | type == "string" and . != "")
          and (.command | type == "array" and length > 0 and all(.[]; type == "string") and .[0] != "")
          and all(.cover, .hero, .logo; type == "string");
        [inputs]
        | if length != 1 or (.[0] | type) != "object" or .[0].version != 1 then halt_error(1) else .[0] end
        | .games //= [] | .art //= {}
        | if (.games | type) != "array" or (.art | type) != "object" then halt_error(1) else . end
        | .games |= map(if type == "object" then .cover //= "" | .hero //= "" | .logo //= "" else . end)
        | if all(.games[]; game) and (.games | map(.id) | length == (unique | length))
             and all(.art[]; texts)
          then . else halt_error(1) end' "$1" 2>/dev/null
}

# games_art_present STORE: of the art files named in STORE, which games_read
# printed, those that exist, NUL-terminated.
games_art_present() {
    local path
    jq -j '(.games[] | .cover, .hero, .logo), .art[][]
        | select(startswith("/") and (contains("\u0000") | not)) | ., "\u0000"' "$1" |
        while IFS= read -r -d '' path; do
            [[ ! -f $path || ! -s $path ]] || printf '%s\0' "$path"
        done
}
