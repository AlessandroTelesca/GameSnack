#!/usr/bin/env bash
# Covers, heroes and logos from SteamGridDB: for the games that have none, and
# for the user to choose from.
#
# usage: artwork.sh apply              library on stdin, the same on stdout with
#                                      empty art filled from the store
#        artwork.sh fetch [LIBRARY]    download what is missing
#        artwork.sh search [ID]        the games of a title, the title on stdin
#        artwork.sh images GAMEID cover|hero|logo|icon [PAGE]
#        artwork.sh pick cover|hero|logo|icon
#                                      download one image, its URL on stdin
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
# It prints one summary line. Exit status of apply and fetch:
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
# search, images and pick are for browsing, on an explicit press of the user.
# They need the key, but neither "onlineArtwork" nor state.json is looked at,
# and they neither take the lock of fetch nor write to its store. They print
# JSON, one object a line, and errors as
#   {"ok": false, "type": "error", "error": {"code": "", "message": ""}}
# with "retryAfter" (seconds) in "error" for rate_limited.
#   search  {"ok": true, "games": [{id, name, verified, year?, exact?}]}
#           With ID "steam:APPID" the game of that appid comes first, "exact";
#           the title may then be empty.
#   images  {"ok": true, "type": "page", "page": N, "more": BOOL,
#            "images": [{id, url, thumb, width, height, style, author}]}
#           then, for each "thumb" which was "", as each arrives,
#           {"ok": true, "type": "thumb", "id": N, "thumb": PATH or ""}
#           and last {"ok": true, "type": "done"}.
#   pick    {"ok": true, "path": PATH}
# Codes and exit status: input 64 (usage) or 65, not_found 66, offline 69,
# rate_limited 75, key_rejected 77, no_key 78, bad_image 65, failed 1.
#
# Thumbnails and picked images are kept in
# ${XDG_CACHE_HOME:-~/.cache}/gamesnack/browse/{thumbs,picked}/, for 7 days and
# up to 200 MiB. A picked file is for manual.sh, which copies it.
#
# Environment, mainly for the tests: GAMESNACK_ARTWORK_LIMIT (games a run, 50),
# GAMESNACK_ARTWORK_DEADLINE (seconds after which no game is started, 600),
# GAMESNACK_ARTWORK_INTERVAL_MS (between requests, 500),
# GAMESNACK_ARTWORK_MAX_WAIT (longest Retry-After waited for, 30; browsing 5),
# GAMESNACK_BROWSE_MAX_BYTES (size of the cache of browsing).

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

usage="usage: artwork.sh apply | fetch [LIBRARY] | search [ID] | images GAMEID KIND [PAGE] | pick KIND"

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
            # The switch is about fetching by itself, not about browsing.
            ((browsing)) || {
                mode=off
                return 0
            }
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
browsing=0
answered_json=0
max_time=60
retry_after=0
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
    local status=$?
    if ((browsing && !answered_json && status)); then
        printf '{"ok":false,"type":"error","error":{"code":"failed","message":"failed, see stderr"}}\n'
    fi
    [[ -z $work ]] || rm -rf -- "${work:?}"
    # Only with the lock: these are another run's files otherwise.
    ((!locked)) || rm -f -- "${store:?}"/.index.?????? "${store:?}"/.dl.??????
}

stop() {
    local pids
    trap '' INT TERM HUP PIPE
    answered_json=1
    # The downloads of thumbnails run beside each other. Of a pipeline "jobs"
    # names the first process only, so curl is in "child".
    pids=$(jobs -p)
    # shellcheck disable=SC2086  # a list of PIDs
    [[ -z $pids$child ]] || kill $pids $child 2>/dev/null || true
    wait 2>/dev/null || true
    exit "$1"
}

# finish STATUS [REASON]: prints the summary and exits.
finish() {
    if ((browsing)); then
        local status=75 code=rate_limited
        (($1 != 77)) || { status=77 code=key_rejected; }
        # A download of a thumbnail only says it by its status.
        ((BASH_SUBSHELL == 0)) || exit "$status"
        die "$code" "$status" "$2"
    fi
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
    local url=$1 status attempt after config meta meta_file=$work/meta.$BASHPID
    for ((attempt = 1; ; attempt++)); do
        pace
        # Here, after all waiting: the game may have been hidden meanwhile.
        # Browsing is asked for by the user, for hidden games too.
        if ((!browsing)); then
            read_hidden
            jq -e --slurpfile game "$work/game" 'all(.[]; . != $game[0].id)' \
                "$work/hidden" >/dev/null || return 3
        fi
        config=""
        # The key goes to the API only, and through stdin, not the command line.
        [[ $url != "$api/"* ]] || config="header = \"Authorization: Bearer $key\""
        rm -f -- "${2:?}"
        # -q has to come first: it keeps ~/.curlrc out.
        printf '%s\n' "$config" | curl -q --config - --silent --globoff --path-as-is \
            --proto =https --connect-timeout 10 --max-time "$max_time" --max-filesize "$3" \
            --user-agent gamesnack --output "$2" \
            --write-out '%{http_code}\n%header{retry-after}\n%{redirect_url}\n' \
            --url "$url" >"$meta_file" 2>/dev/null 9<&- &
        child=$!
        status=0
        await || status=$?
        case $status in
            0) ;;
            23)
                warn "cannot write to the store"
                ((!browsing || BASH_SUBSHELL)) || die failed 1 "cannot write to the cache"
                exit 1
                ;;
            63) return 2 ;;
            *) return 1 ;;
        esac
        mapfile -t meta <"$meta_file"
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
            retry_after=$((after < 3600 ? after : 3600))
            set_not_before $((EPOCHSECONDS + retry_after))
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
    # The index is fetch's to write.
    if ((browsing)); then
        printf '%s\n' "$1" >"$work/notBefore"
        mv -fT -- "$work/notBefore" "$browse/notBefore"
        return
    fi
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

# api_get PATH [TYPE of "data", "array"]: the answer goes to $work/body; sets outcome to ok, missing,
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
                if jq -e --arg type "${2-array}" '.success == true and (.data | type) == $type' \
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

# download URL KIND DIR NAME [PART_DIR]: saves DIR/NAME.EXT and sets outcome to
# ok (and file, NAME.EXT), rejected, error or hidden.
download() {
    local url=$1 kind=$2 dir=$3 name=$4 part hops=0 status ext size
    part=$(mktemp "${5-$dir}/.dl.XXXXXX")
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
                file=$name.$ext
                mv -fT -- "$part" "$dir/$file"
                for ext in png jpg webp; do
                    [[ $file == *".$ext" ]] || rm -f -- "${dir:?}/${name:?}.${ext:?}"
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
                    download "$url" "$kind" "$store" "$sha-$kind"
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

# ---------------------------------------------------------------- browsing

browse=""
page_size=20
thumb_jobs=4
# Portrait covers and wide heroes in every size and style, still pictures only.
browse_filters="types=static&nsfw=false&humor=false&epilepsy=false"

# die CODE STATUS MESSAGE. Not to be called in a subshell.
die() {
    answered_json=1
    jq -cn --arg code "$1" --arg message "$3" --argjson after "$retry_after" '
        {ok: false, type: "error", error: ({code: $code, message: $message}
          + if $code == "rate_limited" then {retryAfter: $after} else {} end)}'
    exit "$2"
}

# reply JQ_ARGS... FILTER: one line.
reply() {
    answered_json=1
    jq -cn "${@:1:$#-1}" "{ok: true} + (${!#})"
}

# Old files go, and the oldest if it is too much. A run which was killed with
# SIGKILL leaves its directory.
prune() {
    local max=${GAMESNACK_BROWSE_MAX_BYTES:-$((200 * 1024 * 1024))} name
    find "$browse" -mindepth 1 -maxdepth 1 -name '.run.*' -mmin +60 -exec rm -rf -- {} + 2>/dev/null || true
    find "$browse/thumbs" "$browse/picked" -type f -mtime +6 -delete 2>/dev/null || true
    while IFS= read -r name; do
        rm -f -- "${browse:?}/${name:?}"
    done < <(find "$browse/thumbs" "$browse/picked" -type f -printf '%T@ %s %P %h\n' 2>/dev/null |
        sort -rn | MAX=$max awk '{ sum += $2; if (sum > ENVIRON["MAX"]) { dir = $0; sub(/.*\//, "", dir); print dir "/" $3 } }')
}

# Up to the point where requests may be made.
start_browsing() {
    local i until=0 stored=0
    browsing=1
    read_settings
    [[ $mode == on ]] || die no_key 78 "no SteamGridDB API key is set"
    for i in curl sha256sum od find awk; do
        command -v "$i" >/dev/null || die failed 1 "$i not found"
    done
    interval=0
    max_wait=${GAMESNACK_ARTWORK_MAX_WAIT:-5}
    [[ $max_wait =~ ^(0|[1-9][0-9]{0,8})$ ]] || die input 64 "not a number: $max_wait"
    max_time=20
    browse=$(xdg "${XDG_CACHE_HOME-}" "${HOME-}/.cache")/gamesnack/browse
    unset SSLKEYLOGFILE
    umask 077
    mkdir -p -- "$browse/thumbs" "$browse/picked" || die failed 1 "cannot create the cache"
    trap cleanup EXIT
    trap 'stop 130' INT
    trap 'stop 143' TERM
    trap 'stop 129' HUP
    trap 'stop 141' PIPE
    prune
    # Beside the cache, so that a finished download is renamed into place.
    work=$(mktemp -d "$browse/.run.XXXXXX") || die failed 1 "cannot write in the cache"
    # What SteamGridDB asked of an earlier run, or of fetch.
    [[ ! -f $browse/notBefore ]] || until=$(<"$browse/notBefore")
    [[ ! -f $store/index.json ]] || stored=$(jq -r '.notBefore | numbers | floor' "$store/index.json" 2>/dev/null) || stored=0
    for i in "$until" "$stored"; do
        [[ $i =~ ^[0-9]{1,12}$ ]] || continue
        if ((i > EPOCHSECONDS && i <= EPOCHSECONDS + 3600)); then
            retry_after=$((i - EPOCHSECONDS))
            die rate_limited 75 "SteamGridDB asked to wait"
        fi
    done
}

# browse_get PATH [TYPE]: api_get, with outcome ok or missing only.
browse_get() {
    api_get "$@"
    [[ $outcome != error ]] || die offline 69 "SteamGridDB cannot be reached"
}

# shellcheck disable=SC2016  # jq variables
found_game='
def found: objects | select((.id | type) == "number" and (.name | type) == "string")
  | {id, name: (.name | gsub("[[:cntrl:]]+"; " ")), verified: (.verified == true)}
    + ((.release_date | numbers | select(. > 0) | {year: (floor | gmtime[0])}) // {});
'

do_search() {
    local query="" appid="" term
    [[ ! ${1-} =~ ^steam:([0-9]{1,12})$ ]] || appid=${BASH_REMATCH[1]}
    start_browsing
    IFS= read -r -n 1000 query || true
    printf '%s' "$query" | jq -Rs '{title: .}' >"$work/game"
    term=$(search_term)
    [[ -n $term || -n $appid ]] || die input 65 "nothing to search for"

    echo null >"$work/exact"
    if [[ -n $appid ]]; then
        browse_get "/games/steam/$appid" object
        [[ $outcome != ok ]] || jq "$found_game"'[.data | found][0]' "$work/body" >"$work/exact"
    fi
    echo '{"data": []}' >"$work/found"
    if [[ -n $term ]]; then
        browse_get "/search/autocomplete/$term"
        [[ $outcome != ok ]] || cp -- "$work/body" "$work/found"
    fi
    jq -c --slurpfile exact "$work/exact" "$found_game"'
        ($exact[0] // null) as $e
        | [if $e then $e + {exact: true} else empty end,
           (.data[] | found | select($e == null or .id != $e.id))]' "$work/found" >"$work/games"
    [[ $(<"$work/games") != "[]" ]] || die not_found 66 "no game of that name was found"
    reply --slurpfile games "$work/games" '{games: $games[0]}'
}

# cached DIR URL: sets name, and file to the image of the URL in DIR, or "".
cached() {
    local found
    name=$(printf '%s' "$2" | sha256sum)
    name=${name%% *}
    file=""
    for found in "$1/$name".{png,jpg,webp}; do
        [[ ! -f $found || ! -s $found ]] || file=$found
    done
    # In use, so not to be pruned.
    [[ -z $file ]] || touch -c -- "$file"
}

# One thumbnail, in a subshell of its own. Status 0 if it is there.
thumb_job() {
    child=""
    trap 'stop 143' TERM
    download "$1" thumb "$browse/thumbs" "$2" "$work"
    [[ $outcome == ok ]]
}

do_images() {
    local sgdb=${1-} kind=${2-} page=${3-0} path id url thumb name file pid status
    local -a waiting=()
    local -A running=()
    [[ $sgdb =~ ^[0-9]{1,12}$ && $page =~ ^(0|[1-9][0-9]{0,3})$ ]] || {
        die input 64 "$usage"
    }
    case $kind in
        cover) path="grids/game/$sgdb?dimensions=600x900,342x482,660x930&styles=alternate,blurred,white_logo,material,no_logo&mimes=image/png,image/jpeg,image/webp" ;;
        hero) path="heroes/game/$sgdb?dimensions=1920x620,3840x1240,1600x650&styles=alternate,blurred,material&mimes=image/png,image/jpeg,image/webp" ;;
        logo) path="logos/game/$sgdb?mimes=image/png,image/webp" ;;
        icon) path="icons/game/$sgdb?mimes=image/png" ;;
        *)
            die input 64 "$usage"
            ;;
    esac
    start_browsing
    browse_get "/$path&$browse_filters&limit=$page_size&page=$page"
    echo '{"data": []}' >"$work/found"
    [[ $outcome != ok ]] || cp -- "$work/body" "$work/found"

    jq -c --arg kind "$kind" --argjson page "$page" --argjson size "$page_size" '
        (if $kind == "logo" then "png|webp" elif $kind == "icon" then "png"
         else "png|jpg|jpeg|webp" end) as $ext
        | def text: if type == "string" then gsub("[[:cntrl:]]+"; " ") else "" end;
        {more: (if (.total | type) == "number" and (.limit | type) == "number"
                then ($page + 1) * .limit < .total else (.data | length) >= $size end),
         images: [.data[] | objects
           | select((.id | type) == "number" and (.thumb | type) == "string"
               and (.url | type) == "string"
               and (.url | test("\\Ahttps://cdn[0-9]?\\.steamgriddb\\.com/[A-Za-z0-9._~/%-]+\\.(\($ext))\\z")))
           | {id, url, thumb, width: ((.width | numbers) // 0), height: ((.height | numbers) // 0),
              style: (.style | text), author: ((.author | objects | .name | text) // "")}]}' \
        "$work/found" >"$work/page"
    if ((page == 0)) && jq -e '.images == []' "$work/page" >/dev/null; then
        die not_found 66 "no image was found"
    fi

    # What is here already is in the first line, the rest is fetched.
    : >"$work/have"
    while IFS=$'\t' read -r id thumb; do
        cached "$browse/thumbs" "$thumb"
        if [[ -n $file ]]; then
            jq -cn --arg id "$id" --arg path "$file" '{($id): $path}' >>"$work/have"
        else
            waiting+=("$id"$'\t'"$thumb"$'\t'"$name")
        fi
    done < <(jq -r '.images[] | [(.id | tostring), (.thumb | gsub("[\t\n]"; ""))] | @tsv' "$work/page")
    reply --argjson page "$page" --slurpfile listing "$work/page" --slurpfile have "$work/have" '
        ($have | add // {}) as $have
        | {type: "page", page: $page, more: $listing[0].more,
           images: [$listing[0].images[] | .thumb = ($have[.id | tostring] // "")]}'

    local next=0
    while ((next < ${#waiting[@]} || ${#running[@]})); do
        if ((next < ${#waiting[@]} && ${#running[@]} < thumb_jobs)); then
            IFS=$'\t' read -r id url name <<<"${waiting[next]}"
            next=$((next + 1))
            thumb_job "$url" "$name" &
            running[$!]="$id $name"
            continue
        fi
        status=0
        wait -n -p pid "${!running[@]}" || status=$?
        read -r id name <<<"${running[$pid]}"
        unset "running[$pid]"
        if ((status == 75 || status == 77)); then
            # shellcheck disable=SC2046  # a list of PIDs
            kill $(jobs -p) 2>/dev/null || true
            wait 2>/dev/null || true
            ((status == 77)) && die key_rejected 77 "SteamGridDB rejected the API key"
            [[ ! -f $browse/notBefore ]] || retry_after=$(($(<"$browse/notBefore") - EPOCHSECONDS))
            die rate_limited 75 "SteamGridDB asked to wait"
        fi
        file=""
        if ((status == 0)); then
            for thumb in "$browse/thumbs/$name".{png,jpg,webp}; do
                [[ ! -f $thumb ]] || file=$thumb
            done
        fi
        reply --argjson id "$id" --arg path "$file" '{type: "thumb", id: $id, thumb: $path}'
    done
    reply '{type: "done"}'
}

do_pick() {
    local kind=${1-} url="" ext='png|jpg|jpeg|webp' name file
    case $kind in
        cover | hero) ;;
        logo) ext='png|webp' ;;
        icon) ext=png ;;
        *)
            die input 64 "$usage"
            ;;
    esac
    start_browsing
    IFS= read -r -n 2000 url || true
    cdn_url "$url" && [[ $url =~ \.($ext)$ ]] || die input 65 "not an image address of SteamGridDB"
    cached "$browse/picked" "$url"
    if [[ -z $file ]]; then
        download "$url" "$kind" "$browse/picked" "$name" "$work"
        case $outcome in
            ok) file=$browse/picked/$file ;;
            error) die offline 69 "SteamGridDB cannot be reached" ;;
            *) die bad_image 65 "the image cannot be used" ;;
        esac
    fi
    reply --arg path "$file" '{path: $path}'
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
    search)
        (($# <= 2)) || {
            die input 64 "$usage"
        }
        do_search "${2-}"
        ;;
    images)
        (($# == 3 || $# == 4)) || {
            die input 64 "$usage"
        }
        do_images "${@:2}"
        ;;
    pick)
        (($# == 2)) || {
            die input 64 "$usage"
        }
        do_pick "$2"
        ;;
    -h | --help) echo "$usage" ;;
    *)
        echo "$usage" >&2
        exit 64
        ;;
esac
