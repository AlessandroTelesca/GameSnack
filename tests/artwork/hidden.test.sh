#!/usr/bin/env bash
# Nothing about hidden games is sent: state.json, also while a run is under way.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

settings_key
state=$XDG_DATA_HOME/gamesnack/state.json
mkdir -p "${state%/*}"
api=https://www.steamgriddb.com/api/v2
nothing="gamesnack artwork: 0 downloaded, 0 not found, 0 failed"

# noted ID KIND: as outcome; a run which asks nothing writes no index.
noted() {
    if [[ -f $index ]]; then outcome "$1" "$2"; else echo -; fi
}

# Forgets the calls, the store and what is hidden.
again() {
    reset_calls
    unroute
    rm -rf -- "${store:?}" "${state:?}"
}

# hide ID...: writes state.json.
hide() {
    jq -n '{version: 1, hidden: $ARGS.positional}' --args "$@" >"$state"
}

# The games asked about, in order: appids and search terms.
asked() {
    requests | sed -nE "s,^auth $api/(grids|heroes|logos)/steam/([0-9]+)\?.*,\2,p;
        s,^auth $api/search/autocomplete/(.*),\1,p;
        s,^auth $api/(grids|heroes|logos)/game/([0-9]+)\?.*,game\2,p" | uniq | paste -sd' '
}

# The most recently played first: 1, 2, Secret, Open.
all=("$(game steam:111 One "" "" "" 40)" "$(game steam:222 Two "" "" "" 30)"
    "$(game lutris:secret Secret "" "" "" 20)" "$(game lutris:open Open "" "" "" 10)")
library "${all[@]}"
search "7|Secret" "8|Open"

# Neither appid nor title of a hidden game is in any request.
again
hide steam:222 lutris:secret
before=$(stat -c '%i %y' "$state")$(<"$state")
fetch
eq "hidden" "0 gamesnack artwork: 6 downloaded, 0 not found, 0 failed, 0 games left" "$status $out"
eq "hidden: asked" "111 Open game8" "$(asked)"
[[ $(requests) != *222* && $(requests) != *[Ss]ecret* && $(requests) != */game/7\?* ]] ||
    fail "a hidden game was sent: $(requests)"
eq "hidden: state only read" "$before" "$(stat -c '%i %y' "$state")$(<"$state")"

# Brought back: fetched at the next run.
reset_calls
hide
fetch
eq "brought back" "222 Secret game7" "$(asked)"
eq "brought back: art" "0 ok ok" "$status $(outcome steam:222 logo) $(outcome lutris:secret cover)"

# Art which is there stays in use, and hidden games lacking none are no matter.
reset_calls
hide steam:222 lutris:secret
[[ -n $(applied steam:222 cover) ]] || fail "the art of a hidden game is not applied"
fetch
eq "all there" "0 gamesnack artwork: nothing to do 0" "$status $out $(calls)"

# Everything hidden.
again
hide steam:111 steam:222 lutris:secret lutris:open
fetch
eq "all hidden" "0 gamesnack artwork: nothing to do 0" "$status $out $(calls)"

# What is not a string does not count, twice is once, and what is not a list
# hides nothing, as the shell has it.
again
printf '{"hidden": [5, null, ["steam:111"], {"id": "steam:111"}, "steam:222", "steam:222"]}' >"$state"
fetch
eq "odd entries" "0 111 Secret game7 Open game8" "$status $(asked)"
for content in '' $' \n\t\n' '{}' '{"hidden": "steam:111"}' '{"hidden": {"steam:111": true}}'; do
    again
    printf '%s' "$content" >"$state"
    fetch
    eq "state '$content'" "0 111 222 Secret game7 Open game8" "$status $(asked)"
done
again
fetch
eq "no state.json" "0 111 222 Secret game7 Open game8" "$status $(asked)"
[[ ! -e $state ]] || fail "state.json was made"

# A state.json which does not tell: nothing is sent, said once.
# unknown DESCRIPTION
unknown() {
    fetch
    eq "$1: status" 65 "$status"
    eq "$1: line" "$nothing, 0 games left; stopped: state.json cannot be read" "$out"
    eq "$1: warning" "gamesnack artwork: state.json cannot be read, so what is hidden is unknown: stopping" "$err"
    eq "$1: calls" 0 "$(calls)"
    no_leftovers "$1"
}
for content in '{' '{"hidden": ["steam:111"],}' '["steam:111"]' '"steam:111"' 'null' '{} {}'; do
    again
    printf '%s' "$content" >"$state"
    unknown "state '$content'"
    eq "state '$content': left alone" "$content" "$(<"$state")"
done
again
mkdir "$state"
unknown "a directory"
rmdir "$state"
ln -s "$tmp/nowhere" "$state"
unknown "a dangling link"
again
hide steam:111
chmod 000 "$state"
# Root reads it all the same.
[[ -r $state ]] || unknown "not readable"

# Hidden while the run is under way: the games still to come are not sent.
again
route '[[ $url != $api/grids/steam/111\?* ]] ||
    printf "{\"hidden\": [\"steam:222\", \"lutris:secret\"]}" >"$XDG_DATA_HOME/gamesnack/state.json"
return 1'
fetch
eq "during a run" "0 gamesnack artwork: 6 downloaded, 0 not found, 0 failed, 0 games left" "$status $out"
eq "during a run: asked" "111 Open game8" "$(asked)"

# The game under way: nothing more about it, nothing noted against it.
# cut DESCRIPTION PATTERN CALLS ID
cut() {
    again
    route "[[ \$url != $2 ]] ||
        printf '{\"hidden\": [\"%s\"]}' '$4' >\"\$XDG_DATA_HOME/gamesnack/state.json\"
    return 1"
    GAMESNACK_ARTWORK_LIMIT=1 fetch
    eq "$1: status" 0 "$status"
    eq "$1: calls" "$3" "$(calls)"
}
library "${all[0]}"
cut "hidden at the listing" '$api/grids/*' 1 steam:111
eq "hidden at the listing: noted" "-" "$(noted steam:111 cover)"
cut "hidden at the image" '$cdn/grids/*' 2 steam:111
eq "hidden at the image: noted" "ok -" "$(outcome steam:111 cover) $(outcome steam:111 hero)"
library "${all[2]}"
cut "hidden at the search" '$api/search/*' 1 lutris:secret
eq "hidden at the search: noted" "-" "$(noted lutris:secret cover)"
rm -- "${state:?}"
unroute
reset_calls
fetch
eq "brought back after that" "0 Secret game7 ok" "$status $(asked) $(outcome lutris:secret hero)"

# Also not after waiting for Retry-After.
library "${all[0]}"
again
route 'printf "{\"hidden\": [\"steam:111\"]}" >"$XDG_DATA_HOME/gamesnack/state.json"
code=429; retry=1; json ""'
fetch
eq "hidden while waiting" "0 1 -" "$status $(calls) $(noted steam:111 cover)"

# It no longer tells: the run ends.
library "${all[@]}"
again
route '[[ $url != $api/heroes/steam/111\?* ]] || printf "{" >"$XDG_DATA_HOME/gamesnack/state.json"
return 1'
fetch
eq "broken during a run" 65 "$status"
eq "broken during a run: line" \
    "gamesnack artwork: 1 downloaded, 0 not found, 0 failed, 4 games left; stopped: state.json cannot be read" "$out"
# The cover, its image and the listing of heroes.
eq "broken during a run: calls" 3 "$(calls)"
no_leftovers "broken during a run"

finish
