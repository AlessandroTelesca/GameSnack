#!/usr/bin/env bash
# Covers, heroes and logos from SteamGridDB, for the games that have none.
#
# usage: artwork.sh apply              library on stdin, the same on stdout with
#                                      empty art filled from the store
#        artwork.sh fetch [LIBRARY]    download what is missing
#
# apply uses no network. It fills only "cover", "hero" and "logo" fields that are
# "", with or without a key. Exit status: 0, 65 stdin is not a JSON array
# (nothing is printed then), 64 usage.
#
# fetch needs "steamGridDbKey" in ${XDG_CONFIG_HOME:-~/.config}/gamesnack/
# settings.json, and "onlineArtwork" not false. Without them it sends nothing.
#
# Nothing is sent about hidden games: the ids in "hidden" of
# ${XDG_DATA_HOME:-~/.local/share}/gamesnack/state.json, which is only read, and
# read again before every request. Without that file, or with an empty one,
# nothing is hidden. If it is there but is not a JSON object or cannot be read,
# nothing is sent. Art already there stays, and apply uses it.
#
# It prints one summary line. Exit status:
#    0  done, nothing to do, switched off or no key
#    1  the store cannot be written, or a tool is missing
#   64  usage
#   65  the library is not a JSON array, or state.json cannot be read
#   66  the LIBRARY given as argument does not exist
#   69  SteamGridDB cannot be reached, or asked to wait; try again later
#   75  another fetch is running
#   77  SteamGridDB rejected the key
#
# The store is ${XDG_DATA_HOME:-~/.local/share}/gamesnack/artwork/steamgriddb/:
# SHA256(id)-{cover,hero,logo}.{png,jpg,webp} and index.json,
#   {version, notBefore, games: {ID: {title, art: {KIND:
#     {outcome: ok|none|nomatch|rejected|error, at, file?}}}}}
#
# Environment, mainly for the tests: GAMESNACK_ARTWORK_LIMIT (games a run, 50),
# GAMESNACK_ARTWORK_DEADLINE (seconds after which no game is started, 600),
# GAMESNACK_ARTWORK_INTERVAL_MS (between requests, 500),
# GAMESNACK_ARTWORK_MAX_WAIT (longest Retry-After waited for, 30).

# No tracing: it would print the key.
set +x
set -euo pipefail
shopt -s nullglob

api=https://www.steamgriddb.com/api/v2
max_image=$((30 * 1024 * 1024))
max_json=$((4 * 1024 * 1024))

warn() {
    printf 'gamesnack artwork: %s\n' "$1" >&2
}

usage="usage: artwork.sh apply | fetch [LIBRARY]"

# xdg VALUE DEFAULT
xdg() {
    if [[ $1 == /* ]]; then
        printf '%s' "$1"
    else
        printf '%s' "$2"
    fi
}

data=$(xdg "${XDG_DATA_HOME-}" "${HOME-}/.local/share")
store=$data/gamesnack/artwork/steamgriddb
state=$data/gamesnack/state.json

# ---------------------------------------------------------------- apply

apply() {
    local file present=() index=/dev/null
    for file in "$store"/*-*.*; do
        [[ ! -f $file || ! -s $file ]] || present+=("${file##*/}")
    done
    [[ ! -f $store/index.json || ! -r $store/index.json ]] || index=$store/index.json

    # shellcheck disable=SC2016  # jq variables
    jq -n --arg store "$store" --rawfile names <(printf '%s\n' "${present[@]}") \
        --rawfile index "$index" '
        (INDEX($names | split("\n")[]; .)) as $present
        | ((try ($index | fromjson | .games | objects) catch null) // {}) as $games
        | [inputs]
        | if length != 1 or (.[0] | type) != "array" then halt_error(1) else .[0] end
        | map(
            . as $game
            | if type != "object" or (.id | type) != "string" then .
              else
                ((try ($games[$game.id] | objects) catch null) // null) as $entry
                # A title decides the match of all but Steam games.
                | if $entry == null or
                     (($game.id | test("\\Asteam:[0-9]{1,12}\\z") | not) and $entry.title != $game.title)
                  then .
                  else
                    reduce ("cover", "hero", "logo") as $kind (.;
                      if .[$kind] != "" then .
                      else
                        ((try ($entry.art[$kind] | select(.outcome == "ok") | .file | strings)
                          catch null) // null) as $file
                        | if $file != null and $present[$file]
                             and ($file | test("\\A[0-9a-f]{64}-\($kind)\\.(png|jpg|webp)\\z"))
                          then .[$kind] = "\($store)/\($file)"
                          else . end
                      end)
                  end
              end)' 2>/dev/null || {
        warn "standard input is not a library"
        exit 65
    }
}

# ---------------------------------------------------------------- fetch

key=""
mode=nokey

read_settings() {
    local file config out
    config=$(xdg "${XDG_CONFIG_HOME-}" "${HOME-}/.config")
    file=$config/gamesnack/settings.json
    [[ -f $file ]] || return 0
    # jq's messages could quote the file, and with it the key.
    out=$(jq -rn '
        [inputs]
        | if length != 1 or (.[0] | type) != "object" then "bad"
          else .[0]
            | (if has("onlineArtwork") and .onlineArtwork != true then "off" else "on" end),
              (.steamGridDbKey // ""
               | if type != "string" then "?"
                 else gsub("\\A\\s+|\\s+\\z"; "")
                   | if test("\\A[A-Za-z0-9._~+/=-]{0,200}\\z") then . else "?" end
                 end)
          end' "$file" 2>/dev/null) || out=bad
    case ${out%%$'\n'*} in
        bad)
            warn "settings.json cannot be read, treated as having no key"
            return 0
            ;;
        off)
            mode=off
            return 0
            ;;
    esac
    [[ $out == *$'\n'* ]] || return 0
    out=${out#*$'\n'}
    if [[ $out == "?" ]]; then
        warn "steamGridDbKey is not a key, ignored"
    elif [[ -n $out ]]; then
        key=$out
        mode=on
    fi
}

work=""
child=""
locked=0
downloaded=0
notfound=0
failed=0
left=0
api_failures=0 # in a row
image_failures=0
answered=0

# The ids of the hidden games, as UserState.qml takes them, into $work/hidden.
# Fails if state.json is there and does not tell.
hidden_ids() {
    if [[ ! -e $state && ! -L $state ]]; then
        echo '[]' >"$work/hidden"
        return
    fi
    [[ -f $state && -r $state ]] || return 1
    jq -Rsc '
        if test("\\A\\s*\\z") then []
        else fromjson
          | if type != "object" then error("not an object")
            else [.hidden | arrays | .[] | strings] | unique end
        end' "$state" >"$work/hidden" 2>/dev/null
}

# Ends the run if it cannot be known what is hidden.
read_hidden() {
    hidden_ids || {
        warn "state.json cannot be read, so what is hidden is unknown: stopping"
        finish 65 "state.json cannot be read"
    }
}

cleanup() {
    [[ -z $work ]] || rm -rf -- "${work:?}"
    # Only with the lock: these are another run's files otherwise.
    ((!locked)) || rm -f -- "${store:?}"/.index.?????? "${store:?}"/.dl.??????
}

stop() {
    trap '' INT TERM HUP
    if [[ -n $child ]]; then
        kill "$child" 2>/dev/null || true
        wait "$child" 2>/dev/null || true
    fi
    exit "$1"
}

# finish STATUS [REASON]: prints the summary and exits.
finish() {
    local line="$downloaded downloaded, $notfound not found, $failed failed, $left games left"
    printf 'gamesnack artwork: %s%s\n' "$line" "${2:+; stopped: $2}"
    exit "$1"
}

check_failures() {
    ((api_failures < 3 && image_failures < 3)) || finish 69 "SteamGridDB cannot be reached"
}

# Runs a command in the background and waits, so that a signal is handled at
# once. $! of a pipeline is its last command.
await() {
    local status=0
    wait "$child" || status=$?
    child=""
    return "$status"
}

last_request=0
pace() {
    local now wait
    now=${EPOCHREALTIME//[!0-9]/}
    wait=$((last_request + interval * 1000 - now))
    if ((wait > 0)); then
        printf -v wait '%d.%06d' $((wait / 1000000)) $((wait % 1000000))
        sleep "$wait" 9<&- &
        child=$!
        await || true
    fi
    last_request=${EPOCHREALTIME//[!0-9]/}
}

# The Retry-After header as seconds.
retry_seconds() {
    local then
    if [[ $1 =~ ^[0-9]{1,9}$ ]]; then
        echo $((10#$1))
    elif [[ $1 =~ ^[A-Za-z0-9\ ,:+-]{5,40}$ ]] && then=$(date -d "$1" +%s 2>/dev/null); then
        echo $((then > EPOCHSECONDS ? then - EPOCHSECONDS : 0))
    else
        echo 5
    fi
}

# request URL FILE MAXBYTES: sets code and redirect. Returns 0 when a server
# answered, 1 on a network error, 2 if the file is too large, 3 without asking
# if the game in $work/game is hidden. Never follows a redirect. Stops the run on
# a rejected key, on lasting rate limiting and on an unreadable state.json.
request() {
    local url=$1 status attempt after config meta
    for ((attempt = 1; ; attempt++)); do
        pace
        # Here, after all waiting: the game may have been hidden meanwhile.
        read_hidden
        jq -e --slurpfile game "$work/game" 'all(.[]; . != $game[0].id)' \
            "$work/hidden" >/dev/null || return 3
        config=""
        # The key goes to the API only, and through stdin, not the command line.
        [[ $url != "$api/"* ]] || config="header = \"Authorization: Bearer $key\""
        rm -f -- "${2:?}"
        # -q has to come first: it keeps ~/.curlrc out.
        printf '%s\n' "$config" | curl -q --config - --silent --globoff --path-as-is \
            --proto =https --connect-timeout 10 --max-time 60 --max-filesize "$3" \
            --user-agent gamesnack --output "$2" \
            --write-out '%{http_code}\n%header{retry-after}\n%{redirect_url}\n' \
            --url "$url" >"$work/meta" 2>/dev/null 9<&- &
        child=$!
        status=0
        await || status=$?
        case $status in
            0) ;;
            23)
                warn "cannot write to the store"
                exit 1
                ;;
            63) return 2 ;;
            *) return 1 ;;
        esac
        mapfile -t meta <"$work/meta"
        code=${meta[0]-000}
        redirect=${meta[2]-}
        if [[ $url == "$api/"* && ($code == 401 || $code == 403) ]]; then
            finish 77 "SteamGridDB rejected the API key"
        fi
        if [[ $code != 429 ]]; then
            ((10#$code >= 500)) || answered=1
            return 0
        fi
        after=$(retry_seconds "${meta[1]-}")
        ((after > 0)) || after=1
        if ((attempt >= 3 || after > max_wait)); then
            set_not_before $((EPOCHSECONDS + (after < 3600 ? after : 3600)))
            finish 69 "SteamGridDB asked to wait"
        fi
        sleep "$after" 9<&- &
        child=$!
        await || true
    done
}

save_index() {
    local pending
    pending=$(mktemp "$store/.index.XXXXXX")
    cat -- "$work/index" >"$pending"
    mv -fT -- "$pending" "$store/index.json"
}

# update_index JQ_ARGS...
update_index() {
    jq "$@" "$work/index" >"$work/index.new"
    mv -f -- "$work/index.new" "$work/index"
    save_index
}

set_not_before() {
    update_index --argjson at "$1" '.notBefore = $at'
}

# record KIND OUTCOME [FILE]: for the game in $work/game.
record() {
    case $2 in
        ok) downloaded=$((downloaded + 1)) ;;
        none | nomatch) notfound=$((notfound + 1)) ;;
        *) failed=$((failed + 1)) ;;
    esac
    # shellcheck disable=SC2016  # jq variables
    update_index --slurpfile game "$work/game" --arg kind "$1" --arg outcome "$2" \
        --arg file "${3-}" --argjson at "$EPOCHSECONDS" '
        $game[0] as $g
        | (.games[$g.id] // {}) as $old
        # Another title: what was found before is another game.
        | (if $g.appid == "" and $old.title != $g.title then {} else $old end) as $entry
        | .games[$g.id] = ($entry + {title: $g.title}
            | .art[$kind] = ({outcome: $outcome, at: $at}
                + if $file == "" then {} else {file: $file} end))'
}

# record_all OUTCOME: every kind that is due.
record_all() {
    local kind
    for kind in "${kinds[@]}"; do
        record "$kind" "$1"
    done
}

# api_get PATH: the answer goes to $work/body; sets outcome to ok, missing,
# error or hidden.
api_get() {
    local status=0
    outcome=error
    request "$api$1" "$work/body" "$max_json" || status=$?
    if ((status == 3)); then
        outcome=hidden
        return 0
    fi
    if ((status == 0)); then
        case $code in
            200)
                if jq -e '.success == true and (.data | type) == "array"' \
                    "$work/body" >/dev/null 2>&1; then
                    outcome=ok
                fi
                ;;
            404) outcome=missing ;;
        esac
    fi
    if [[ $outcome == error ]]; then
        api_failures=$((api_failures + 1))
    else
        api_failures=0
    fi
}

# Image hosts of SteamGridDB. The strict characters keep out user names, ports,
# backslashes and line breaks.
cdn_url() {
    local LC_ALL=C
    local pattern='^https://cdn[0-9]?\.steamgriddb\.com/[A-Za-z0-9._~/%-]+(\?[A-Za-z0-9._~%=&-]*)?$'
    [[ $1 =~ $pattern ]]
}

# image_type FILE: prints png, jpg or webp; fails for anything else.
image_type() {
    local head
    head=$(head -c 12 -- "$1" | od -An -v -tx1 | tr -d ' \n')
    case $head in
        89504e470d0a1a0a*) echo png ;;
        ffd8ff*) echo jpg ;;
        52494646????????57454250) echo webp ;;
        *) return 1 ;;
    esac
}

# download URL KIND: sets outcome to ok (and file), rejected, error or hidden.
download() {
    local url=$1 kind=$2 part hops=0 status ext size
    part=$(mktemp "$store/.dl.XXXXXX")
    outcome=rejected
    file=""
    while cdn_url "$url"; do
        status=0
        request "$url" "$part" "$max_image" || status=$?
        if ((status == 3)); then
            outcome=hidden
            break
        fi
        if ((status == 1)); then
            outcome=error
            break
        fi
        ((status == 0)) || break
        case $code in
            200)
                size=0
                [[ ! -f $part ]] || size=$(stat -c %s -- "$part")
                ((size >= 100 && size <= max_image)) || break
                ext=$(image_type "$part") || break
                [[ $kind != logo || $ext != jpg ]] || break
                file=$sha-$kind.$ext
                mv -fT -- "$part" "$store/$file"
                for ext in png jpg webp; do
                    [[ $file == *".$ext" ]] || rm -f -- "${store:?}/${sha:?}-${kind:?}.${ext:?}"
                done
                outcome=ok
                break
                ;;
            301 | 302 | 303 | 307 | 308)
                hops=$((hops + 1))
                ((hops <= 3)) || break
                url=$redirect
                ;;
            408 | 5??)
                outcome=error
                break
                ;;
            *) break ;;
        esac
    done
    rm -f -- "${part:?}"
    if [[ $outcome == error ]]; then
        image_failures=$((image_failures + 1))
    elif [[ $outcome != hidden ]]; then
        image_failures=0
    fi
}

# Titles for comparison: case, punctuation and trademark signs do not count, and
# neither does an edition that is the same game. Remasters and the like differ.
# shellcheck disable=SC2016  # jq variables
titles='
def clean: gsub("[™®©℠]|\\((tm|r|c)\\)"; ""; "i") | gsub("[[:cntrl:]]+"; " ");
def norm: clean | ascii_downcase | gsub("[\u0027’‘`´]"; "") | gsub("&"; " and ")
  | gsub("[^\\p{L}\\p{M}\\p{N}+]+"; " ") | gsub("\\A | \\z"; "");
def edition: "(game of the year( edition)?|goty( edition)?|standard edition)";
'

# The search term of the game in $work/game, encoded; empty if it has none.
search_term() {
    jq -r "$titles"'
        .title
        | if (norm | length) == 0 or (norm | length) > 200 then ""
          else clean
            | (sub("[\\s:,\\-–—(\\[]*\\b\(edition)[)\\]]?\\s*\\z"; ""; "i")) as $short
            | (if ($short | norm) == "" then . else $short end)
            | gsub("\\A\\s+|\\s+\\z"; "") | @uri
          end' "$work/game"
}

# The id of the one search result that has the title, or nothing.
search_match() {
    jq -r --slurpfile game "$work/game" "$titles"'
        ($game[0].title | norm) as $full
        | ($full | sub(" \(edition)\\z"; "")) as $short
        | [.data[] | objects
           | select((.name | type) == "string" and (.id | type) == "number")
           | {id, name: (.name | norm), verified: (.verified == true)}] as $found
        | first(($full, $short) as $want
            | [$found[] | select(.name == $want)]
            # Of several games of one name only a single verified one counts.
            | if length > 1 then map(select(.verified)) else . end
            | select(length > 0)
            | if length == 1 then .[0].id else "" end) // ""' "$work/body"
}

# pick KIND: the first usable image of the listing in $work/body.
pick() {
    jq -r --arg kind "$1" '
        (if $kind == "logo" then "png|webp" else "png|jpg|jpeg|webp" end) as $ext
        | first(.data[] | objects | .url | strings
            | select(test("\\Ahttps://cdn[0-9]?\\.steamgriddb\\.com/[A-Za-z0-9._~/%-]+\\.(\($ext))\\z"))) // ""' \
        "$work/body"
}

# fetch_game JSON
fetch_game() {
    local appid sgdb target term fields path url kind
    local filters="types=static&nsfw=false&humor=false&epilepsy=false"
    printf '%s\n' "$1" >"$work/game"
    mapfile -t fields < <(jq -r '.appid, (.kinds | join(" "))' "$work/game")
    appid=${fields[0]}
    read -ra kinds <<<"${fields[1]}"
    # Ids are anything at all; their hash is a safe file name.
    sha=$(jq -j .id "$work/game" | sha256sum)
    sha=${sha%% *}

    if [[ -n $appid ]]; then
        target=steam/$appid
    else
        term=$(search_term)
        sgdb=""
        if [[ -n $term ]]; then
            api_get "/search/autocomplete/$term"
            case $outcome in
                ok) sgdb=$(search_match) ;;
                hidden) return 0 ;;
                error)
                    record_all error
                    check_failures
                    return 0
                    ;;
            esac
        fi
        if [[ ! $sgdb =~ ^[0-9]{1,12}$ ]]; then
            record_all nomatch
            return 0
        fi
        target=game/$sgdb
    fi

    for kind in "${kinds[@]}"; do
        case $kind in
            cover) path="grids/$target?dimensions=600x900&styles=alternate,white_logo,material&mimes=image/png,image/jpeg,image/webp" ;;
            hero) path="heroes/$target?dimensions=1920x620,3840x1240&styles=alternate,material&mimes=image/png,image/jpeg,image/webp" ;;
            logo) path="logos/$target?mimes=image/png,image/webp" ;;
        esac
        api_get "/$path&$filters"
        file=""
        case $outcome in
            ok)
                url=$(pick "$kind")
                if [[ -n $url ]]; then
                    download "$url" "$kind"
                elif jq -e '.data == []' "$work/body" >/dev/null; then
                    outcome=none
                else
                    outcome=rejected
                fi
                ;;
            missing) outcome=none ;;
        esac
        # Nothing is noted: all is still due when the game is brought back.
        [[ $outcome != hidden ]] || return 0
        record "$kind" "$outcome" "$file"
        check_failures
    done
}

fetch() {
    local library cache file present=() games index=/dev/null not_before i
    local limit=${GAMESNACK_ARTWORK_LIMIT:-50} deadline=${GAMESNACK_ARTWORK_DEADLINE:-600}
    interval=${GAMESNACK_ARTWORK_INTERVAL_MS:-500}
    max_wait=${GAMESNACK_ARTWORK_MAX_WAIT:-30}
    for i in "$limit" "$deadline" "$interval" "$max_wait"; do
        [[ $i =~ ^(0|[1-9][0-9]{0,8})$ ]] || {
            warn "not a number: $i"
            exit 64
        }
    done

    read_settings
    case $mode in
        off)
            echo "gamesnack artwork: switched off"
            return
            ;;
        nokey)
            echo "gamesnack artwork: no API key, nothing to do"
            return
            ;;
    esac

    if (($#)); then
        library=$1
        [[ -f $library ]] || {
            warn "no such library file"
            exit 66
        }
    else
        cache=$(xdg "${XDG_CACHE_HOME-}" "${HOME-}/.cache")
        library=$cache/gamesnack/library.json
        [[ -f $library ]] || {
            echo "gamesnack artwork: no library yet, nothing to do"
            return
        }
    fi

    for i in curl flock sha256sum od; do
        command -v "$i" >/dev/null || {
            warn "$i not found"
            exit 1
        }
    done

    trap cleanup EXIT
    trap 'stop 130' INT
    trap 'stop 143' TERM
    trap 'stop 129' HUP
    unset SSLKEYLOGFILE
    umask 077
    mkdir -p -- "$store"
    # The lock is on the directory, so there is no lock file.
    exec 9<"$store"
    flock -n 9 || {
        warn "another fetch is running"
        exit 75
    }
    locked=1
    # Left by a run that was killed.
    rm -f -- "${store:?}"/.index.?????? "${store:?}"/.dl.??????
    work=$(mktemp -d)
    read_hidden

    [[ ! -f $store/index.json ]] || index=$store/index.json
    # A damaged index is dropped: all it holds can be fetched again.
    jq -n --rawfile raw "$index" '
        ((try ($raw | fromjson | objects) catch null) // {})
        | {version: 1,
           notBefore: ((.notBefore | numbers) // 0),
           games: ((.games | objects) // {}
             | with_entries(select(.value | type == "object")
                 | .value.art |= ((objects
                     | with_entries(select(.value | type == "object" and (.at | type) == "number"))) // {})))}' \
        >"$work/index"

    not_before=$(jq -r '.notBefore | floor' "$work/index")
    if ((not_before > EPOCHSECONDS && not_before <= EPOCHSECONDS + 3600)); then
        echo "gamesnack artwork: waiting, as SteamGridDB asked"
        exit 69
    fi

    for file in "$store"/*-*.*; do
        [[ ! -f $file || ! -s $file ]] || present+=("${file##*/}")
    done

    # One game a line: those never tried first, then the recently played.
    # shellcheck disable=SC2016  # jq variables
    jq -rn --slurpfile hidden "$work/hidden" --slurpfile index "$work/index" --rawfile names <(printf '%s\n' "${present[@]}") \
        --arg store "$store" --argjson now "$EPOCHSECONDS" '
        (INDEX($names | split("\n")[]; .)) as $present
        | [inputs]
        | if length != 1 or (.[0] | type) != "array" then halt_error(1) else .[0] end
        | [.[] | objects
           | select((.id | type) == "string" and .id != "" and (.id | contains("\u0000") | not))]
        | unique_by(.id)
        | INDEX($hidden[0][]; .) as $off
        | map(select(.id as $id | $off | has($id) | not))
        | map(
            . as $game
            | (if .id | test("\\Asteam:[0-9]{1,12}\\z") then .id[6:] else "" end) as $appid
            | ((.title | strings) // "") as $title
            | ($index[0].games[.id] // {}) as $old
            | (if $appid == "" and $old.title != $title then {} else $old end) as $entry
            | [("cover", "hero", "logo") as $kind
               | ($game[$kind] // "") as $have
               | select($have == "" or ($have | type == "string" and startswith($store + "/")))
               | $entry.art[$kind] as $last
               | select(
                   if $last == null then true
                   elif $last.outcome == "ok" then $present[($last.file | strings) // "-"] | not
                   elif $last.outcome == "none" or $last.outcome == "nomatch" then
                     $now - $last.at >= 30 * 86400
                   elif $last.outcome == "rejected" then $now - $last.at >= 86400
                   else true end)
               | $kind] as $due
            | select($due != [])
            | {id, title: $title, appid: $appid, kinds: $due,
               tried: ([$entry.art[]?.at] | max // 0),
               played: ((.lastPlayed | numbers) // 0)})
        | sort_by([.tried, -.played, .id])[] | tojson' "$library" >"$work/games" 2>/dev/null || {
        warn "the library file is not a library"
        exit 65
    }

    mapfile -t games <"$work/games"
    if ((${#games[@]} == 0)); then
        echo "gamesnack artwork: nothing to do"
        return
    fi

    left=${#games[@]}
    SECONDS=0
    for ((i = 0; i < ${#games[@]} && i < limit; i++)); do
        ((SECONDS < deadline)) || break
        fetch_game "${games[i]}"
        left=$((left - 1))
    done

    ((!failed || answered)) || finish 69 "SteamGridDB cannot be reached"
    finish 0
}

case ${1-} in
    apply)
        (($# == 1)) || {
            echo "$usage" >&2
            exit 64
        }
        apply
        ;;
    fetch)
        (($# <= 2)) || {
            echo "$usage" >&2
            exit 64
        }
        shift
        fetch "$@"
        ;;
    -h | --help) echo "$usage" ;;
    *)
        echo "$usage" >&2
        exit 64
        ;;
esac
