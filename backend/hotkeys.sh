#!/usr/bin/env bash
# The hotkeys: global keys, which only the compositor can have. They are written
# to a file of GameSnack's own, which the compositor's config includes. The
# settings page talks to this (Hotkeys.qml).
#
# usage: hotkeys.sh [--json] status     what is set, and whether it can be
#        hotkeys.sh [--json] check      a key press on stdin: which combination
#                                       it is, and whether it can be set
#        hotkeys.sh [--json] set        a combination for an action, on stdin
#        hotkeys.sh [--json] remove     an action, on stdin
#        hotkeys.sh [--json] reload     "status", after having the compositor read
#                                       its config again if it must be told
#
# Actions: "toggle" (show or hide), "show", "hide", "nav" (keyboard navigation),
# "settings".
# Standard input is one JSON object:
#   check   {"action": A, "press": {"key": Qt::Key, "scan": scan code,
#                                   "mods": Qt::KeyboardModifiers}}
#   set     {"action": A, "key": "Super+Shift+G", "include": true, "manual": true}
#   remove  {"action": A}
# "include": true allows "set" to add the include line to the compositor's
# config, which it needs once. The user is asked first. "manual": true has it
# write its own file only, for the user to add the line. While that file is there
# and the config does not load it, "set" goes on in that way on its own.
#
# niri and Mango are written for. niri's config takes the include line at its
# top, where what the user binds comes later and so wins; in Mango's the first
# of two binds wins, so it goes at the end.
#
# What is in the file is made of the actions, this program's own path and
# combinations which match the rules here: nothing from the input is run.
#
# --json prints one line on stdout:
#   {"ok": true, ...} or {"ok": false, "error": {"status": N, "message": ""}}
#
# Exit status:
#    0  done
#    1  something cannot be read or written, a tool is missing, or the
#       compositor refuses the result
#   64  usage
#   65  unusable input or a combination which cannot be used
#   69  the compositor is not one whose config can be written
#   73  the include line is needed and "include" was not given
#   75  another change is still running
#
# Environment: XDG_CONFIG_HOME, NIRI_CONFIG, NIRI_SOCKET as for niri;
# HOME and MANGO_INSTANCE_SIGNATURE as for Mango; GAMESNACK_LOCK_WAIT (seconds,
# 10) and what says which compositor runs (see lib/compositor.sh,
# GAMESNACK_COMPOSITOR among them).
set -euo pipefail
shopt -s nullglob
export LC_ALL=C.UTF-8

root=$(dirname -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")")
config_home=${XDG_CONFIG_HOME-}
[[ $config_home == /* ]] || config_home=${HOME-}/.config
actions=(toggle show hide nav settings)
max_input=4096
json=0
# Temporary files and directories, removed however this ends.
pending=()
pending_dirs=()
# Our own file, made new for a change which has not yet gone through.
made=""
# The compositor, as lib/compositor.sh names it and as it is spoken of.
name=""
shown_name=""
# shellcheck source=backend/lib/compositor.sh
. "$root/backend/lib/compositor.sh"

# respond JQ_ARGS... FILTER: the one line of --json.
respond() {
    jq -nc "${@:1:$#-1}" "${!#}"
}

# die STATUS MESSAGE. Not to be called in a subshell.
die() {
    printf 'gamesnack hotkeys: %s\n' "$2" >&2
    if ((json)); then
        respond --argjson status "$1" --arg message "$2" '{ok: false, error: {status: $status, message: $message}}'
    fi
    exit "$1"
}

cleanup() {
    ((${#pending[@]} == 0)) || rm -f -- "${pending[@]}"
    [[ -z $made ]] || rm -f -- "$made"
    ((${#pending_dirs[@]} == 0)) || rm -rf --one-file-system -- "${pending_dirs[@]}"
}

# ------------------------------------------------------------------ keys

# The names which a combination may end in, and how a key press is named: XKB
# names, of the key without Shift, as compositors match them.
# shellcheck disable=SC2016  # jq variables
keys='
def qt: {shift: 33554432, ctrl: 67108864, alt: 134217728, meta: 268435456, keypad: 536870912, altgr: 1073741824};
def has_bit($bit): (. / $bit | floor) % 2 == 1;
def named: {"32": "space", "16777217": "Tab", "16777218": "Tab", "16777219": "BackSpace",
  "16777220": "Return", "16777221": "KP_Enter", "16777222": "Insert", "16777223": "Delete",
  "16777224": "Pause", "16777225": "Print", "16777226": "Print", "16777232": "Home", "16777233": "End",
  "16777234": "Left", "16777235": "Up", "16777236": "Right", "16777237": "Down", "16777238": "Prior",
  "16777239": "Next", "16777254": "Scroll_Lock", "16777301": "Menu",
  "196": "adiaeresis", "214": "odiaeresis", "220": "udiaeresis"};
# By the place of the key (evdev code) and what it says, with or without Shift,
# on a German or a US layout.
def placed: {
  "2": {"49": "1", "33": "1"}, "3": {"50": "2", "34": "2", "64": "2"},
  "4": {"51": "3", "167": "3", "35": "3"}, "5": {"52": "4", "36": "4"}, "6": {"53": "5", "37": "5"},
  "7": {"54": "6", "38": "6", "94": "6"}, "8": {"55": "7", "47": "7", "38": "7"},
  "9": {"56": "8", "40": "8", "42": "8"}, "10": {"57": "9", "41": "9", "40": "9"},
  "11": {"48": "0", "61": "0", "41": "0"},
  "12": {"223": "ssharp", "63": "ssharp", "45": "minus", "95": "minus"},
  "13": {"16781905": "dead_acute", "16781904": "dead_acute", "61": "equal", "43": "equal"},
  "26": {"220": "udiaeresis", "91": "bracketleft", "123": "bracketleft"},
  "27": {"43": "plus", "42": "plus", "93": "bracketright", "125": "bracketright"},
  "39": {"214": "odiaeresis", "59": "semicolon", "58": "semicolon"},
  "40": {"196": "adiaeresis", "39": "apostrophe", "34": "apostrophe"},
  "41": {"16781906": "dead_circumflex", "176": "dead_circumflex", "96": "grave", "126": "grave"},
  "43": {"35": "numbersign", "39": "numbersign", "92": "backslash", "124": "backslash"},
  "51": {"44": "comma", "59": "comma", "60": "comma"},
  "52": {"46": "period", "58": "period", "62": "period"},
  "53": {"45": "minus", "95": "minus", "47": "slash", "63": "slash"},
  "86": {"60": "less", "62": "less"}};
def keypad: {"55": "KP_Multiply", "71": "KP_Home", "72": "KP_Up", "73": "KP_Prior", "74": "KP_Subtract",
  "75": "KP_Left", "76": "KP_Begin", "77": "KP_Right", "78": "KP_Add", "79": "KP_End", "80": "KP_Down",
  "81": "KP_Next", "82": "KP_Insert", "83": "KP_Delete", "96": "KP_Enter", "98": "KP_Divide"};
# Without Shift a key says its own name, wherever it is.
def symbols: {"35": "numbersign", "39": "apostrophe", "43": "plus", "44": "comma", "45": "minus",
  "46": "period", "47": "slash", "59": "semicolon", "60": "less", "61": "equal", "91": "bracketleft",
  "92": "backslash", "93": "bracketright", "96": "grave", "223": "ssharp", "16781904": "dead_grave",
  "16781905": "dead_acute", "16781906": "dead_circumflex"};
def names: [range(65; 91) | [.] | implode] + [range(0; 10) | tostring] + [range(1; 36) | "F\(.)"]
  + [named[]] + [placed[][]] + [keypad[]] + [symbols[]] | unique;

# The name of the key of a press {key, scan, mods}, or "".
def key_name:
  .key as $key | (.scan - 8 | tostring) as $place | .mods as $mods
  | if ($mods | has_bit(qt.keypad)) and keypad[$place] != null then keypad[$place]
    elif $key >= 65 and $key <= 90 then [$key] | implode
    elif $key >= 16777264 and $key <= 16777298 then "F\($key - 16777263)"
    elif named[$key | tostring] != null then named[$key | tostring]
    elif placed[$place][$key | tostring] != null then placed[$place][$key | tostring]
    elif $mods | has_bit(qt.shift) | not then
      (if $key >= 48 and $key <= 57 then [$key] | implode else symbols[$key | tostring] // "" end)
    else "" end;
def combination($name):
  .mods as $mods
  | ([["Super", qt.meta], ["Ctrl", qt.ctrl], ["Alt", qt.alt], ["Shift", qt.shift]]
     | map(. as [$text, $bit] | select($mods | has_bit($bit)) | $text)) + [$name] | join("+");

# As it is shown to the user.
def shown:
  {"adiaeresis": "Ä", "odiaeresis": "Ö", "udiaeresis": "Ü", "ssharp": "ß", "comma": ",", "period": ".",
   "minus": "-", "plus": "+", "numbersign": "#", "less": "<", "slash": "/", "semicolon": ";",
   "apostrophe": "’", "bracketleft": "[", "bracketright": "]", "backslash": "\\", "equal": "=",
   "grave": "`", "dead_grave": "`", "dead_acute": "´", "dead_circumflex": "^", "space": "Space",
   "Prior": "Page Up", "Next": "Page Down", "KP_Multiply": "Num *", "KP_Home": "Num 7", "KP_Up": "Num 8",
   "KP_Prior": "Num 9", "KP_Subtract": "Num -", "KP_Left": "Num 4", "KP_Begin": "Num 5",
   "KP_Right": "Num 6", "KP_Add": "Num +", "KP_End": "Num 1", "KP_Down": "Num 2", "KP_Next": "Num 3",
   "KP_Insert": "Num 0", "KP_Delete": "Num ,", "KP_Enter": "Num Enter", "KP_Divide": "Num /"} as $pretty
  | split("+") | .[-1] |= ($pretty[.] // .) | join("+");

# Of a combination "Super+Shift+G": why it cannot be a hotkey, or "".
def refusal:
  split("+") as $parts | $parts[-1] as $name | $parts[:-1] as $mods
  | if ($name | IN(names[]) | not) or $mods != (["Super", "Ctrl", "Alt", "Shift"] | map(select(IN($mods[])))) then
      "That is not a combination GameSnack knows."
    elif ($name | test("\\AF[0-9]+\\z") | not) and ($mods - ["Shift"]) == [] then
      "Hold Super, Ctrl or Alt with it, or use an F key."
    elif $mods == ["Ctrl"] and ($name | IN("comma", "F", "Z", "A", "C", "V", "X")) then
      "GameSnack uses \(shown) itself."
    else "" end;

'

# label COMBINATION
label() {
    jq -rn --arg key "$1" "$keys"'$key | shown'
}

# ------------------------------------------------------------------ niri
# All that knows niri is here. Each compositor has:
#   NAME_paths        sets "config", "config_dir", "ours"; "include_line", which
#                     is added to the config, and "manual_line", with the full
#                     path, for any file of it; "where" ("top" or "end") that
#                     goes and "why"; "wins" ("first" or "last"), which of two
#                     binds of a combination counts
#   NAME_read_config  what the config says: "included", "bound", "bound_after"
#   NAME_read_ours    "hotkey", from our file
#   NAME_written      our file, from "hotkey"
#   NAME_try          that into a temporary file, "fresh", checked
#   NAME_apply        our file and, if allowed, the line in the config
#   NAME_blocked      adds to "blocked", why the line cannot be added
#   NAME_reload       has the compositor read a changed file

# Reads a KDL file, as niri's: "include PATH", "bind COMBINATION WHAT" for every
# bind in "binds", and "modkey NAME", tab separated, in the order of the file.
# What is commented out, also by "/-", does not count.
# shellcheck disable=SC2016  # awk
kdl='
{ text = text $0 "\n" }
function token(type, value) { types[++count] = type; values[count] = value }
function tokenize(   i, c, n, start, depth, hashes, close_, value) {
    n = length(text)
    i = 1
    while (i <= n) {
        c = substr(text, i, 1)
        if (substr(text, i, 2) == "//") {
            while (i <= n && substr(text, i, 1) != "\n") i++
        } else if (substr(text, i, 2) == "/*") {
            depth = 1
            i += 2
            while (i <= n && depth > 0) {
                if (substr(text, i, 2) == "/*") { depth++; i += 2 }
                else if (substr(text, i, 2) == "*/") { depth--; i += 2 }
                else i++
            }
        } else if (substr(text, i, 2) == "/-") {
            token("slashdash", ""); i += 2
        } else if (c == "\n" || c == ";") {
            token("end", ""); i++
        } else if (c == "\\") {
            # The node goes on on the next line.
            i++
            while (i <= n && substr(text, i, 1) != "\n") i++
            i++
        } else if (c == "{" || c == "}" || c == "=") {
            token(c, ""); i++
        } else if (c == " " || c == "\t" || c == "\r") {
            i++
        } else if (match(substr(text, i), /^r?#*"/)) {
            start = substr(text, i, RLENGTH)
            hashes = gsub(/#/, "#", start)
            raw = hashes > 0 || substr(start, 1, 1) == "r"
            i += RLENGTH
            value = ""
            close_ = "\""
            while (hashes-- > 0) close_ = close_ "#"
            while (i <= n && substr(text, i, length(close_)) != close_) {
                if (!raw && substr(text, i, 1) == "\\") {
                    value = value substr(text, i + 1, 1)
                    i += 2
                } else {
                    value = value substr(text, i, 1)
                    i++
                }
            }
            i += length(close_)
            token("string", value)
        } else {
            value = ""
            while (i <= n && index(" \t\r\n;{}=\"\\", substr(text, i, 1)) == 0 && substr(text, i, 2) != "//" &&
                    substr(text, i, 2) != "/*") {
                value = value substr(text, i, 1)
                i++
            }
            token("word", value)
        }
    }
}
function clean(value) { gsub(/[\t\r\n]+/, " ", value); return value }
# The nodes from token "at" up to the brace which closes them. "path" is their
# parent, "" at the top; "off" says that it is commented out.
function nodes(at, path, off,   name, args, title, skip, gone, key, body) {
    while (at <= count) {
        if (types[at] == "end") { at++; continue }
        if (types[at] == "}") return at + 1
        skip = off
        if (types[at] == "slashdash") {
            skip = 1; at++
            while (types[at] == "end") at++
        }
        name = values[at]; at++
        args = ""; title = ""; body = ""
        while (at <= count && types[at] != "end" && types[at] != "}") {
            gone = 0
            if (types[at] == "slashdash") { gone = 1; at++ }
            if (types[at] == "{") {
                if (path == "" && name == "binds") at = nodes(at + 1, "binds", skip || gone)
                else if (path == "" && name == "input") at = nodes(at + 1, "input", skip || gone)
                else if (path == "binds") { at = actions_(at + 1); if (!gone) body = found }
                else at = nodes(at + 1, "other", skip || gone)
            } else if (types[at + 1] == "=") {
                key = values[at]
                if (!gone && key == "hotkey-overlay-title") title = values[at + 2]
                at += 3
            } else {
                if (!gone && args == "") args = values[at]
                at++
            }
        }
        if (skip) continue
        if (path == "" && name == "include" && args != "") print "include\t" clean(args)
        else if (path == "input" && name == "mod-key" && args != "") print "modkey\t" clean(args)
        else if (path == "binds") print "bind\t" clean(name) "\t" clean(title != "" ? title : body)
    }
    return at
}
# The inside of a bind, as text, into "found".
function actions_(at,   depth, result) {
    depth = 1
    result = ""
    while (at <= count) {
        if (types[at] == "{") depth++
        else if (types[at] == "}") { depth--; if (depth == 0) break }
        else if (types[at] == "string") result = result (result == "" ? "" : " ") "\"" values[at] "\""
        else if (types[at] == "word") result = result (result == "" ? "" : " ") values[at]
        else if (types[at] == "=") result = result "="
        at++
    }
    found = result
    return at + 1
}
END { tokenize(); nodes(1, "", 0) }
'

niri_paths() {
    config=${NIRI_CONFIG-}
    [[ -n $config ]] || config=$config_home/niri/config.kdl
    [[ $config == /* ]] || config=$PWD/$config
    config_dir=${config%/*}
    # Includes are found beside the path given, not beside what it links to.
    ours=$config_dir/gamesnack.kdl
    include_line='include "gamesnack.kdl"'
    local quoted=${ours//\\/\\\\}
    manual_line="include \"${quoted//\"/\\\"}\""
    where=top
    why="niri lets the later of two binds of a key win, so there your own stay in force."
    wins=last
}

# The command which the compositor runs. Its own PATH may lack ~/.local/bin.
command_path() {
    local link=${HOME-}/.local/bin/gamesnack
    if [[ $link -ef $root/bin/gamesnack ]]; then
        printf '%s' "$link"
    else
        printf '%s' "$root/bin/gamesnack"
    fi
}

# walk FILE DEPTH: what the config says, its includes followed. Sets "included"
# if one of them is our file, and fills "bound" with "COMBINATION<tab>WHAT" of
# all other files.
walk() {
    local file=$1 depth=$2 type value what path output
    ((depth < 10)) || return 0
    [[ -f $file && -r $file ]] || return 0
    output=$(awk "$kdl" "$file") || die 1 "cannot read $file"
    while IFS=$'\t' read -r type value what; do
        case $type in
            include)
                path=$value
                [[ $path != "~/"* ]] || path=${HOME-}/${path#"~/"}
                [[ $path == /* ]] || path=${file%/*}/$path
                if [[ $(realpath -m -- "$path") == "$(realpath -m -- "$ours")" ]]; then
                    included=1
                else
                    walk "$path" $((depth + 1))
                fi
                ;;
            modkey) modkey=$value ;;
            bind)
                bound+=("$value"$'\t'"$what")
                bound_after+=("$included")
                ;;
        esac
    done <<<"$output"
}

niri_read_config() {
    included=0
    bound=()
    bound_after=()
    modkey=Super
    walk "$config" 0
}

# normal COMBINATION: the same for every way to write it.
normal() {
    local part mods=() key="" parts
    IFS=+ read -ra parts <<<"${1,,}"
    # "Super++" is not written by anyone: "+" is "plus" in a config.
    for part in "${parts[@]}"; do
        [[ $part != mod ]] || part=${modkey,,}
        case $part in
            super | win) mods+=(super) ;;
            ctrl | control) mods+=(ctrl) ;;
            alt | shift | hyper | iso_level3_shift | iso_level5_shift) mods+=("$part") ;;
            page_up) key=prior ;;
            page_down) key=next ;;
            *) key=$part ;;
        esac
    done
    printf '%s+%s' "$(printf '%s\n' "${mods[@]}" | sort -u | tr '\n' +)" "$key"
}

# taken_by COMBINATION: into "taken" what the user's own config has it do, or
# nothing, and into "theirs_win" whether that bind beats ours, which it does from
# the side of our line which "wins" says.
taken_by() {
    local want index side=0
    [[ $wins == first ]] || side=1
    taken=""
    theirs_win=1
    want=$(normal "$1")
    for index in "${!bound[@]}"; do
        [[ $(normal "${bound[index]%%$'\t'*}") == "$want" ]] || continue
        taken=${bound[index]#*$'\t'}
        ((included)) && [[ ${bound_after[index]-0} != "$side" ]] || {
            theirs_win=1
            return 0
        }
        theirs_win=0
    done
}

# Fills "hotkey" with what our file binds.
niri_read_ours() {
    local type value what action
    no_hotkeys
    [[ -f $ours ]] || return 0
    while IFS=$'\t' read -r type value what; do
        [[ $type == bind ]] || continue
        for action in "${actions[@]}"; do
            [[ $what != "$(title "$action")" ]] || hotkey[$action]=$value
        done
    done < <(awk "$kdl" "$ours")
}

title() {
    case $1 in
        toggle) echo "Show or hide GameSnack" ;;
        show) echo "Show GameSnack" ;;
        hide) echo "Hide GameSnack" ;;
        nav) echo "GameSnack keyboard navigation" ;;
        settings) echo "Open GameSnack's settings" ;;
    esac
}

# Our file, from "hotkey".
niri_written() {
    local action command
    command=$(command_path)
    command=${command//\\/\\\\}
    command=${command//\"/\\\"}
    echo "// Generated by GameSnack, from its settings (Behavior > Hotkeys). Do not edit:"
    echo "// it is written anew from there. niri's config includes this file: take that"
    echo "// line out before deleting it, as a missing file is an error to niri."
    for action in "${actions[@]}"; do
        [[ -z ${hotkey[$action]} ]] || break
    done
    [[ -n ${hotkey[$action]} ]] || return 0
    echo "binds {"
    for action in "${actions[@]}"; do
        [[ -n ${hotkey[$action]} ]] || continue
        printf '    %s hotkey-overlay-title="%s" { spawn "%s" "%s"; }\n' \
            "${hotkey[$action]}" "$(title "$action")" "$command" "$action"
    done
    echo "}"
}

# validate FILE: of a whole config, as niri does it. Sets "complaint".
validate() {
    local output
    command -v niri >/dev/null || die 1 "niri not found"
    output=$(NO_COLOR=1 niri validate -c "$1" 2>&1) && return
    # The lines which say what is wrong, without the drawing around them.
    complaint=$(printf '%s\n' "$output" | sed 's/\x1b\[[0-9;]*m//g' | grep -E '×|╰─▶|^ +│ [^ ]|╰── ' |
        sed -E 's/^[[:space:]]*(×|╰─▶|│|[· ]*╰──)[[:space:]]*//' | head -n 4 | tr '\n' ' ')
    complaint=${complaint:-$(printf '%s' "$output" | tail -n 3 | tr '\n' ' ')}
    return 1
}

# with_line FILE: the config with the include line at its top, where all which
# the user binds comes after it, and so wins. Line ends stay as they are.
with_line() {
    local end=$'\n' first="" skip=0
    IFS= read -r first <"$1" || true
    [[ $first != *$'\r' ]] || end=$'\r\n'
    # A byte order mark, or a line which says the version of KDL, stays first.
    if [[ $first == $'\xef\xbb\xbf'* ]]; then
        printf '\xef\xbb\xbf'
        skip=3
    fi
    if [[ ${first#$'\xef\xbb\xbf'} == "/- kdl-version"* ]]; then
        head -n 1 -- "$1" | tail -c +$((skip + 1))
        skip=$(head -n 1 -- "$1" | wc -c)
    fi
    printf '%s%s' "$include_line" "$end"
    tail -c +$((skip + 1)) -- "$1"
}

niri_blocked() {
    :
}

# niri reads a changed file of its config by itself.
niri_reload() {
    :
}

niri_try() {
    fresh=$(mktemp "$config_dir/.gamesnack-XXXXXX.kdl") || die 1 "cannot write in $config_dir"
    pending+=("$fresh")
    niri_written >"$fresh" || die 1 "cannot write $fresh"
    validate "$fresh" || die 1 "niri would not accept the change, nothing was changed: $complaint"
}

# apply ALLOW_INCLUDE: writes "hotkey" to our file, and the include line to
# the config if it is not there and that is allowed. Both are checked together
# by niri before either takes its place.
niri_apply() {
    local allow=$1 check fresh backup add=0
    read_config
    ((included)) || add=1
    if ((add)); then
        ((allow)) || die 73 "niri's config does not include $ours yet"
        writable_config
    fi
    [[ -d $config_dir && -w $config_dir ]] || die 1 "cannot write in $config_dir"
    [[ ! -e $ours || (-f $ours && -w $ours) ]] || die 1 "cannot write $ours"
    # Left by a run that was killed.
    rm -f -- "${config_dir:?}"/.gamesnack-??????.kdl
    # Included and gone: niri refuses its config like that. An empty file mends it.
    if ((!add)) && [[ ! -e $ours ]]; then
        : >"$ours" || die 1 "cannot write $ours"
    fi
    validate "$config" || die 1 "niri's config has an error already, nothing was changed: $complaint"

    fresh=$(mktemp "$config_dir/.gamesnack-XXXXXX.kdl") || die 1 "cannot write in $config_dir"
    pending+=("$fresh")
    niri_written >"$fresh" || die 1 "cannot write $fresh"
    # The config as it will be, but with the new file under its temporary name.
    check=$(mktemp "$config_dir/.gamesnack-XXXXXX.kdl") || die 1 "cannot write in $config_dir"
    pending+=("$check")
    {
        printf 'include "%s"\n' "${fresh##*/}"
        sed '1s/^\xef\xbb\xbf//; /^\/- kdl-version/d' "$config"
    } >"$check" || die 1 "cannot write $check"
    validate "$check" || die 1 "niri would not accept the change, nothing was changed: $complaint"

    chmod 644 "$fresh"
    [[ ! -e $ours ]] || chmod --reference="$ours" "$fresh"
    # Should the config not get its line, a new file is not to stay: it would
    # say that the user adds the line.
    [[ -e $ours ]] || made=$ours
    mv -fT -- "$fresh" "$ours" || die 1 "cannot write $ours"
    ((add)) || return 0

    local new
    new=$(mktemp "${target%/*}/.gamesnack-XXXXXX.kdl") || die 1 "cannot write in ${target%/*}"
    pending+=("$new")
    with_line "$target" >"$new" || die 1 "cannot write $new"
    chmod --reference="$target" "$new"
    # As the whole of it will be, read where niri will read it.
    cp -- "$new" "$check" || die 1 "cannot write $check"
    validate "$check" || die 1 "niri would not accept the change, its config is as before: $complaint"
    backup=$(backup_name)
    cp -p -- "$target" "$backup" || die 1 "cannot make a copy of the config, which is as before"
    sync -- "$new" 2>/dev/null || true
    mv -fT -- "$new" "$target" || die 1 "cannot write $target"
    made=""
}

# ------------------------------------------------------------------ Mango
# All that knows Mango is here. Its config is lines of "key=value"; what is wrong
# with one it reports and passes over, and of two binds of a combination the
# first wins.

# The process of the Mango this runs under, "" if none is to be found: its socket
# is named mango-<pid>.sock.
mango_pid() {
    local socket=${MANGO_INSTANCE_SIGNATURE-} comm=""
    [[ ${socket##*/} =~ ^mango-([0-9]+)\.sock$ ]] || return 0
    { read -r comm <"/proc/${BASH_REMATCH[1]}/comm"; } 2>/dev/null || return 0
    [[ $comm != mango ]] || printf '%s' "${BASH_REMATCH[1]}"
}

# Mango reads ~/.config/mango/config.conf, else config.toml there, else those in
# /etc/mango; or the file of its "-c". "./" in "source" is beside that file, or
# in ~/.config/mango.
mango_paths() {
    local pid argument args=() given="" next=0 cwd
    pid=$(mango_pid)
    mango_running=$pid
    config=""
    if [[ -n $pid && -r /proc/$pid/cmdline ]]; then
        mapfile -d '' args <"/proc/$pid/cmdline" 2>/dev/null || true
        for argument in "${args[@]:1}"; do
            if ((next)); then
                given=$argument
                next=0
            elif [[ $argument == -c ]]; then
                next=1
            elif [[ $argument == -c?* ]]; then
                given=${argument#-c}
            fi
        done
        if [[ -n $given && $given != /* ]]; then
            cwd=$(readlink -- "/proc/$pid/cwd") || cwd=${HOME-}
            given=$cwd/$given
        fi
    fi
    mango_given=$given
    if [[ -n $given ]]; then
        config=$given
    else
        config=${HOME-}/.config/mango/config.conf
        if [[ ! -e $config && -e ${config%.conf}.toml ]]; then
            config=${config%.conf}.toml
        fi
    fi
    config_dir=${config%/*}
    ours=$config_dir/gamesnack.conf
    include_line='source=./gamesnack.conf'
    wins=first
    if mango_toml; then
        local quoted=${ours//\\/\\\\}
        manual_line="source = \"${quoted//\"/\\\"}\""
        where=top
        why="Above the first [section] heading: below one the line belongs to that section."
    else
        manual_line="source=$ours"
        where=end
        why="Mango takes the first of two binds of a key, so there your own stay in force."
    fi
}

# Whether that config is TOML, which takes other lines.
mango_toml() {
    local line
    [[ $config != *.conf ]] || return 1
    [[ $config != *.toml ]] || return 0
    [[ -f $config ]] || return 1
    while IFS= read -r line || [[ -n $line ]]; do
        line=${line#"${line%%[![:space:]]*}"}
        [[ -z $line || $line == "#"* ]] || break
    done <"$config"
    [[ $line == "["* ]]
}

# trimmed TEXT: into "trimmed".
trim() {
    trimmed=${1#"${1%%[![:space:]]*}"}
    trimmed=${trimmed%"${trimmed##*[![:space:]]}"}
}

# A "#" after a space, outside quotes, starts a comment. Into "uncommented".
uncomment() {
    local text=$1 i c quote=""
    uncommented=$text
    [[ $text == *"#"* ]] || return 0
    for ((i = 0; i < ${#text}; i++)); do
        c=${text:i:1}
        if [[ -n $quote ]]; then
            [[ $c != "$quote" ]] || quote=""
        elif [[ $c == "'" || $c == '"' ]]; then
            quote=$c
        elif [[ $c == "#" ]] && ((i > 0)) && [[ ${text:i-1:1} == [[:space:]] ]]; then
            uncommented=${text:0:i}
            return 0
        fi
    done
}

# "$name" and "${name}" of the variables set so far. Into "expanded".
expand() {
    local rest=$1 pattern='\$(\{([^}]*)\}|([A-Za-z_][A-Za-z0-9_]*))' found variable
    expanded=""
    while [[ $rest =~ $pattern ]]; do
        found=${BASH_REMATCH[0]}
        variable=${BASH_REMATCH[2]:-${BASH_REMATCH[3]}}
        expanded+=${rest%%"$found"*}
        if [[ -n $variable && -v variables[$variable] ]]; then
            expanded+=${variables[$variable]}
        else
            expanded+=$found
        fi
        rest=${rest#*"$found"}
    done
    expanded+=$rest
}

# The combination of a bind's two first fields, as normal() reads one.
mango_combination() {
    local part parts out="" key=$2
    IFS=+ read -ra parts <<<"${1,,}"
    for part in "${parts[@]}"; do
        trim "$part"
        case $trimmed in
            super | super_l | super_r | code:133 | code:134) out+=Super+ ;;
            ctrl | ctrl_l | ctrl_r | code:37 | code:105) out+=Ctrl+ ;;
            alt | alt_l | alt_r | code:64 | code:108) out+=Alt+ ;;
            shift | shift_l | shift_r | code:50 | code:62) out+=Shift+ ;;
            hyper | hyper_l | hyper_r) out+=Hyper+ ;;
        esac
    done
    combination=$out$key
}

# mango_lines FILE: its settings, one "key=value" per line, as Mango reads them.
mango_lines() {
    local line key value
    [[ -f $1 && -r $1 ]] || return 0
    while IFS= read -r line || [[ -n $line ]]; do
        line=${line%$'\r'}
        [[ $line != "#"* && $line == *=* ]] || continue
        uncomment "$line"
        [[ $uncommented == *=* ]] || continue
        trim "${uncommented%%=*}"
        key=$trimmed
        trim "${uncommented#*=}"
        value=$trimmed
        if ((${#value} >= 2)) && [[ $value == \"*\" || $value == \'*\' ]]; then
            trim "${value:1:${#value}-2}"
            value=$trimmed
        fi
        printf '%s=%s\n' "$key" "$value"
    done <"$1"
}

# mango_walk FILE DEPTH: what the config says, what it sources followed.
mango_walk() {
    local file=$1 depth=$2 line key value path mods symbol function rest argument
    ((depth < 10)) || return 0
    while IFS= read -r line; do
        key=${line%%=*}
        expand "${line#*=}"
        value=$expanded
        case $key in
            var)
                [[ $value == *,* ]] || continue
                trim "${value%%,*}"
                symbol=$trimmed
                trim "${value#*,}"
                [[ ! $symbol =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || variables[$symbol]=$trimmed
                ;;
            key_mode) mode=${value:0:27} ;;
            auto_reload_config) auto_reload=$value ;;
            source*)
                path=$value
                case $path in
                    ./*) path=$config_dir/${path#./} ;;
                    "~" | "~/"*) path=${HOME-}${path#"~"} ;;
                    /*) ;;
                    *) path=${HOME-}/$path ;;
                esac
                if [[ $(realpath -m -- "$path") == "$(realpath -m -- "$ours")" ]]; then
                    included=1
                    mode_at_include=$mode
                else
                    mango_walk "$path" $((depth + 1))
                fi
                ;;
            bind*)
                [[ $key =~ ^bind[slrpcn]*$ ]] || continue
                IFS=, read -r mods symbol function rest <<<"$value"
                [[ -n $function ]] || continue
                trim "$symbol"
                symbol=$trimmed
                trim "$function"
                function=$trimmed
                trim "$rest"
                argument=$trimmed
                mango_combination "$mods" "$symbol"
                bound+=("$combination"$'\t'"$function${argument:+ $argument}")
                bound_after+=("$included")
                ;;
        esac
    done < <(mango_lines "$file")
}

mango_read_config() {
    local -A variables=()
    included=0
    bound=()
    bound_after=()
    modkey=Super
    mode=default
    mode_at_include=""
    auto_reload=1
    mango_walk "$config" 0
    # Where our line is to go: at the end.
    ((included)) || mode_at_include=$mode
}

mango_read_ours() {
    local line value mods symbol function argument action part parts
    no_hotkeys
    while IFS= read -r line; do
        [[ $line == bind=* ]] || continue
        value=${line#*=}
        IFS=, read -r mods symbol function argument <<<"$value"
        for action in "${actions[@]}"; do
            [[ $function == spawn && $argument == *" $action" ]] || continue
            hotkey[$action]=""
            IFS=+ read -ra parts <<<"$mods"
            for part in "${parts[@]}"; do
                part=${part,,}
                [[ $part == none ]] || hotkey[$action]+=${part^}+
            done
            hotkey[$action]+=$symbol
        done
    done < <(mango_lines "$ours")
}

# Our file, from "hotkey". Its binds are of every key mode, and the one in force
# where the file is read holds again after them.
mango_written() {
    local action command mods symbol
    command=$(command_path)
    echo "# Generated by GameSnack, from its settings (Behavior > Hotkeys). Do not edit:"
    echo "# it is written anew from there. Mango's config reads this file by the line"
    echo "# $include_line: take that line out before deleting the file."
    for action in "${actions[@]}"; do
        [[ -z ${hotkey[$action]} ]] || break
    done
    [[ -n ${hotkey[$action]} ]] || return 0
    echo "key_mode=common"
    for action in "${actions[@]}"; do
        [[ -n ${hotkey[$action]} ]] || continue
        symbol=${hotkey[$action]##*+}
        mods=NONE
        if [[ ${hotkey[$action]} == *+* ]]; then
            mods=${hotkey[$action]%+*}
            mods=${mods^^}
        fi
        printf "bind=%s,%s,spawn,'%s' %s\n" "$mods" "$symbol" "$command" "$action"
    done
    printf 'key_mode=%s\n' "${mode_at_include:-default}"
}

# Why the command cannot stand in Mango's config, or nothing: it would be cut at
# a comma, and some signs mean something there. A value holds 255 bytes.
mango_command_problem() {
    local command LC_ALL=C
    command=$(command_path)
    if [[ $command == *[\'\"\$\`,\\[:cntrl:]]* ]] || ((${#command} > 180)); then
        printf 'Mango cannot be given the path %s in a bind. Bind it yourself' "$command"
    fi
}

# The program to check a config with: the installed one, else the one running.
mango_program() {
    program=$(command -v mango) || program=""
    [[ -n $program || -z ${mango_running-} ]] || program=/proc/$mango_running/exe
    [[ -n $program && -x $program ]]
}

# mango_check FILE LINE: Mango reads the config together with FILE, a new file of
# ours, without starting. Fails, with "complaint", if it has something against
# that file: anything wrong in it, or a combination in line LINE of it (0: none)
# which is bound elsewhere. What is wrong elsewhere is the user's own.
mango_check() {
    local new=$1 wanted=$2 check runtime output block="" line
    mango_program || die 1 "mango not found, to check the change with. Nothing was changed."
    check=$(mktemp "$config_dir/.gamesnack-XXXXXX.conf") || die 1 "cannot write in $config_dir"
    pending+=("$check")
    {
        # Alone where no line can follow the config's.
        if [[ -r $config ]] && ! mango_toml; then
            cat -- "$config"
        fi
        printf '\nsource=./%s\n' "${new##*/}"
    } >"$check" || die 1 "cannot write $check"
    # A runtime directory of its own: what is found wrong is written there, where
    # the running Mango would show it.
    runtime=$(mktemp -d) || die 1 "cannot make a temporary directory"
    pending_dirs+=("$runtime")
    output=$(XDG_RUNTIME_DIR=$runtime timeout 5 "$program" -c "$check" -p 2>&1 </dev/null) || true
    [[ $output != *"Usage: mango"* && $output != *"invalid option"* ]] ||
        die 1 "this Mango cannot check a config (mango -p). Nothing was changed."
    output=$(printf '%s\n' "$output" | sed 's/\x1b\[[0-9;]*m//g')
    complaint=""
    while IFS= read -r line; do
        if [[ $line == "[ERROR]"* || $line == "[WARN]"* ]]; then
            mango_judge "$block" "$new" "$wanted" || return 1
            block=""
        fi
        block+=$line$'\n'
    done <<<"$output"
    mango_judge "$block" "$new" "$wanted"
}

# mango_judge MESSAGE NEW LINE: one of its messages, see above.
mango_judge() {
    local block=$1 new=${2##*/} wanted=$3 file number line mine=0 other=""
    [[ $block == *"/$new"* ]] || return 0
    # Not a mistake: a key the layout of the config lacks still works.
    [[ $block != *"matched by keysym"* ]] || return 0
    if [[ $block != *"conflict"* ]]; then
        complaint=$(printf '%s' "$block" | tr '\n' ' ')
        return 1
    fi
    # Between the file to be replaced and the new one: the same bind twice.
    [[ $block != *"\"$ours\""* ]] || return 0
    while IFS= read -r line; do
        [[ $line =~ File\ \"(.*)\",\ line\ ([0-9]+) ]] || continue
        file=${BASH_REMATCH[1]}
        number=${BASH_REMATCH[2]}
        if [[ $file == *"/$new" ]]; then
            [[ $number != "$wanted" ]] || mine=1
        else
            other=$(sed -n "${number}p" -- "$file" 2>/dev/null) || other=""
        fi
    done <<<"$block"
    ((mine)) || return 0
    # The bind without its combination.
    other=${other#*,}
    other=${other#*,}
    trim "${other//,/ }"
    complaint=$trimmed
    return 2
}

# mango_try: writes "hotkey" to a temporary file, "fresh", and has Mango check it.
# Dies if it is refused. "action" is the one being set, if any.
mango_try() {
    local line=0 status=0
    fresh=$(mktemp "$config_dir/.gamesnack-XXXXXX.conf") || die 1 "cannot write in $config_dir"
    pending+=("$fresh")
    mango_written >"$fresh" || die 1 "cannot write $fresh"
    if [[ -n ${hotkey[$action]} ]]; then
        line=$(grep -n -- " $action\$" "$fresh")
        line=${line%%:*}
    fi
    mango_check "$fresh" "$line" || status=$?
    ((status != 2)) || die 65 "$(label "${hotkey[$action]}") is taken in Mango's config: ${complaint:0:80}"
    ((status == 0)) || die 1 "Mango would not accept the change, nothing was changed: ${complaint:0:200}"
}

mango_apply() {
    local allow=$1 fresh backup add=0 new problem
    mango_read_config
    problem=$(obstacle)
    [[ -z $problem ]] || die 1 "$problem"
    ((included)) || add=1
    if ((add)); then
        ((allow)) || die 73 "Mango's config does not include $ours yet"
        writable_config
    fi
    [[ -d $config_dir && -w $config_dir ]] || die 1 "cannot write in $config_dir"
    [[ ! -e $ours || (-f $ours && -w $ours) ]] || die 1 "cannot write $ours"
    # Left by a run that was killed.
    rm -f -- "${config_dir:?}"/.gamesnack-??????.conf
    mango_try
    chmod 644 "$fresh"
    [[ ! -e $ours ]] || chmod --reference="$ours" "$fresh"
    ((!add)) || [[ -e $ours ]] || made=$ours
    mv -fT -- "$fresh" "$ours" || die 1 "cannot write $ours"
    if ((add)); then
        new=$(mktemp "${target%/*}/.gamesnack-XXXXXX.conf") || die 1 "cannot write in ${target%/*}"
        pending+=("$new")
        {
            cat -- "$target"
            # On a line of its own.
            [[ -z $(tail -c 1 -- "$target") ]] || echo
            printf '%s\n' "$include_line"
        } >"$new" || die 1 "cannot write $new"
        chmod --reference="$target" "$new"
        backup=$(backup_name)
        cp -p -- "$target" "$backup" || die 1 "cannot make a copy of the config, which is as before"
        sync -- "$new" 2>/dev/null || true
        mv -fT -- "$new" "$target" || die 1 "cannot write $target"
        made=""
    fi
    mango_reload
}

mango_blocked() {
    if [[ ! -e $config ]]; then
        # A file of the user's would take the place of the whole of that one.
        if [[ -z $mango_given && -f /etc/mango/config.conf ]]; then
            blocked+=": Mango uses /etc/mango/config.conf. Copy that there first"
        fi
    elif mango_toml; then
        blocked="$config is TOML, to which GameSnack cannot add its line"
    fi
}

# Mango reads its config again by itself when a file of it changes, unless told
# not to.
mango_reload() {
    [[ $auto_reload == 0 && -n ${MANGO_INSTANCE_SIGNATURE-} ]] || return 0
    timeout 2 mmsg dispatch reload_config >/dev/null 2>&1 ||
        printf 'gamesnack hotkeys: could not have Mango read its config again\n' >&2
}

# ------------------------------------------------------------------ whichever

# use NAME: the compositor the rest is about.
use() {
    name=$1
    shown_name=$name
    [[ $name != mango ]] || shown_name=Mango
    "${name}_paths"
}

read_config() {
    "${name}_read_config"
}

read_ours() {
    "${name}_read_ours"
}

written() {
    "${name}_written"
}

# apply ALLOW_INCLUDE MANUAL
apply() {
    if (($2)); then
        manual_apply
    else
        "${name}_apply" "$1"
    fi
}

# Our own file alone, whatever the config is like: the user adds the line.
manual_apply() {
    local problem
    problem=$(obstacle)
    [[ -z $problem ]] || die 1 "$problem"
    [[ -d $config_dir && -w $config_dir ]] || die 1 "cannot write in $config_dir"
    [[ ! -e $ours || (-f $ours && -w $ours) ]] || die 1 "cannot write $ours"
    # Left by a run that was killed.
    rm -f -- "${config_dir:?}"/.gamesnack-??????."${ours##*.}"
    "${name}_try"
    chmod 644 "$fresh"
    [[ ! -e $ours ]] || chmod --reference="$ours" "$fresh"
    mv -fT -- "$fresh" "$ours" || die 1 "cannot write $ours"
    "${name}_reload"
}

no_hotkeys() {
    local each
    for each in "${actions[@]}"; do
        hotkey[$each]=""
    done
}

# Why the line cannot be added to the config, or nothing, into "blocked"; else
# where the change goes into "target".
auto_blocked() {
    blocked=""
    if [[ ! -e $config && ! -L $config ]]; then
        blocked="$shown_name's config $config is not there"
    elif ! target=$(readlink -e -- "$config"); then
        blocked="the link $config leads nowhere"
    elif [[ ! -f $target || ! -r $target ]]; then
        blocked="cannot read $config"
    elif [[ ! -w $target || ! -w ${target%/*} ]]; then
        local what=$target
        [[ $target == "$config" ]] || what="$target, to which $config links,"
        blocked="$what is not writable"
    fi
    "${name}_blocked"
}

writable_config() {
    auto_blocked
    [[ -z $blocked ]] || die 1 "$blocked"
}

# The name of the copy of the config, one which is free.
backup_name() {
    local name=$config.gamesnack-backup stamp
    if [[ -e $name || -L $name ]]; then
        printf -v stamp '%(%Y%m%d-%H%M%S)T' -1
        name=$name-$stamp
        [[ ! -e $name ]] || name=$name-$$
    fi
    printf '%s' "$name"
}

lock() {
    [[ -d $config_dir ]] || die 1 "$shown_name's config $config is not there"
    # On the directory, so there is no lock file.
    exec 9<"$config_dir"
    flock -w "${GAMESNACK_LOCK_WAIT:-10}" 9 || die 75 "another change is still running"
}

# ------------------------------------------------------------------ commands

# Standard input, one JSON object, into "input".
read_input() {
    input=$(head -c $((max_input + 1)))
    ((${#input} <= max_input)) || die 65 "the input is too large"
    printf '%s' "$input" | jq -ne '[inputs] | length == 1 and (.[0] | type) == "object"' >/dev/null 2>&1 ||
        die 65 "standard input is not a JSON object"
    action=$(printf '%s' "$input" | jq -r '.action | strings')
    case $action in
        toggle | show | hide | nav | settings) ;;
        *) die 65 "unknown action" ;;
    esac
}

supported() {
    local found
    found=$(compositor)
    [[ $found == niri || $found == mango ]] ||
        die 69 "GameSnack can set hotkeys for niri and Mango only. Bind the command yourself."
    use "$found"
}

# Why our file cannot be written, or nothing.
obstacle() {
    if [[ -d $config_dir && ! -w $config_dir ]]; then
        printf 'cannot write in %s' "$config_dir"
    elif [[ $name == mango ]]; then
        mango_command_problem
    fi
}

# state: the answer of "status", and of what changes something.
state() {
    local action found problem="" list=() known=0
    found=$(compositor)
    declare -A hotkey=()
    no_hotkeys
    local included=0 config="" ours="" config_dir="" include_line="" manual_line="" where="" why="" wins=first
    local blocked="" manual=0
    if [[ $found == niri || $found == mango ]]; then
        known=1
        use "$found"
        read_config
        read_ours
        problem=$(obstacle)
        if ((!included)); then
            auto_blocked
            [[ ! -e $ours ]] || manual=1
        fi
    else
        name=$found
        shown_name=$found
    fi
    for action in "${actions[@]}"; do
        taken="" theirs_win=1
        [[ -z ${hotkey[$action]} ]] || taken_by "${hotkey[$action]}"
        list+=("$action" "${hotkey[$action]}" "$([[ -z ${hotkey[$action]} ]] || label "${hotkey[$action]}")" "$taken"
            "$theirs_win")
    done
    if ((json)); then
        respond --arg compositor "$name" --arg name "$shown_name" --argjson known "$known" \
            --arg problem "$problem" --arg config "$config" --arg file "$ours" \
            --arg line "$include_line" --argjson included "$included" --arg command "$(command_path)" \
            --argjson manual "$manual" --arg manualLine "$manual_line" --arg where "$where" --arg why "$why" \
            --arg blocked "$blocked" \
            '{ok: true, compositor: $compositor, name: $name, supported: ($known == 1), problem: $problem,
              config: $config, file: $file, line: $line, included: ($included == 1), command: $command,
              manual: ($manual == 1), manualLine: $manualLine, where: $where, why: $why, blocked: $blocked,
              binds: ([$ARGS.positional | range(0; length; 5) as $i | .[$i:$i + 5]
                  | {key: .[0], value: {key: .[1], label: .[2], taken: .[3], theirsWin: (.[4] == "1")}}]
                  | from_entries)}' \
            --args "${list[@]}"
    else
        ((known)) || printf 'compositor: not supported, bind the commands yourself\n'
        ((!manual)) || printf '%s does not load %s\n' "$config" "$ours"
        [[ -z $problem ]] || printf '%s\n' "$problem"
        for action in "${actions[@]}"; do
            printf '%-9s %s\n' "$action" "${hotkey[$action]:-none}"
        done
    fi
}

do_status() {
    state
}

# refuse_key COMBINATION: dies if it cannot be set for "action".
refuse_key() {
    local reason taken other
    reason=$(jq -rn --arg key "$1" "$keys"'$key | refusal')
    [[ -z $reason ]] || die 65 "$reason"
    for other in "${actions[@]}"; do
        [[ $other == "$action" || -z ${hotkey[$other]} || $(normal "${hotkey[$other]}") != "$(normal "$1")" ]] ||
            die 65 "$(label "$1") is already the hotkey for \"$(title "$other")\"."
    done
    taken_by "$1"
    [[ -z $taken ]] || die 65 "$(label "$1") is taken in $shown_name's config: ${taken:0:80}"
    # Mango has this one itself, before what a config says.
    [[ $name != mango || ! $1 =~ ^Ctrl\+Alt\+F([1-9]|1[0-2])$ ]] ||
        die 65 "Mango switches to another terminal with $(label "$1")."
}

do_check() {
    local key needs=0 blocked=""
    read_input
    supported
    key=$(printf '%s' "$input" | jq -r "$keys"'.press
        | if ([.key, .scan, .mods] | all(type == "number" and . == floor)) | not then ""
          else key_name as $name | if $name == "" then "" else combination($name) end end' 2>/dev/null) ||
        die 65 "that is not a key press"
    [[ -n $key ]] || die 65 "That key cannot be used here. Bind it in $shown_name's config yourself."
    [[ $name != mango || ! -d $config_dir ]] || lock
    declare -A hotkey=()
    read_config
    read_ours
    refuse_key "$key"
    problem=$(obstacle)
    [[ -z $problem ]] || die 1 "$problem"
    # Not while our file is there: the user adds the line then.
    if ((!included)) && [[ ! -e $ours ]]; then
        needs=1
        auto_blocked
    fi
    # Mango also takes for one what is written differently, such as a key by its
    # code: it is asked.
    if [[ $name == mango ]]; then
        # The same key by its code, which is what the press says.
        local scan fresh
        scan=$(printf '%s' "$input" | jq -r '.press.scan')
        taken_by "${key%"${key##*+}"}code:$scan"
        [[ -z $taken ]] || die 65 "$(label "$key") is taken in Mango's config: ${taken:0:80}"
        if [[ -d $config_dir ]] && mango_program; then
            hotkey[$action]=$key
            mango_try
        fi
    fi
    if ((json)); then
        respond --arg key "$key" --arg label "$(label "$key")" --argjson needs "$needs" \
            --arg compositor "$name" --arg name "$shown_name" --arg where "$where" --arg blocked "$blocked" \
            --arg config "$config" --arg file "$ours" --arg line "$include_line" --arg backup "$(backup_name)" \
            '{ok: true, key: $key, label: $label, needsInclude: ($needs == 1), compositor: $compositor,
              name: $name, where: $where, blocked: $blocked, config: $config, file: $file, line: $line,
              backup: $backup}'
    else
        printf '%s\n' "$key"
    fi
}

do_set() {
    local key allow manual
    read_input
    key=$(printf '%s' "$input" | jq -r '.key | strings')
    allow=$(printf '%s' "$input" | jq -r 'if .include == true then 1 else 0 end')
    manual=$(printf '%s' "$input" | jq -r 'if .manual == true then 1 else 0 end')
    supported
    # Without a config of the user's there may be no directory for our file.
    ((!manual)) || mkdir -p -- "$config_dir" 2>/dev/null || die 1 "cannot write in $config_dir"
    lock
    declare -A hotkey=()
    read_config
    read_ours
    # Also keeps anything but a combination out of the file.
    [[ $key =~ ^[A-Za-z0-9_+]{1,60}$ ]] || die 65 "That is not a combination GameSnack knows."
    refuse_key "$key"
    hotkey[$action]=$key
    if ((included || allow)); then
        manual=0
    elif [[ -e $ours ]]; then
        manual=1
    fi
    apply "$allow" "$manual"
    state
}

# The file is emptied, never deleted: a config may load it in a way which is not
# seen here, and to niri and Mango a missing file is an error.
do_remove() {
    read_input
    supported
    lock
    declare -A hotkey=()
    read_ours
    if [[ -n ${hotkey[$action]} ]]; then
        hotkey[$action]=""
        read_config
        if ((included)); then
            apply 0 0
        else
            written >"$ours" || die 1 "cannot write $ours"
        fi
    fi
    state
}

do_reload() {
    local auto_reload=1
    supported
    read_config
    ((!included)) || "${name}_reload"
    state
}

command=""
problem=""
bound_after=()
for argument; do
    case $argument in
        --json) json=1 ;;
        status | check | set | remove | reload)
            [[ -z $command ]] || problem="more than one command"
            command=$argument
            ;;
        *) problem="unexpected argument" ;;
    esac
done

for tool in jq flock awk realpath; do
    command -v "$tool" >/dev/null || {
        printf 'gamesnack hotkeys: %s not found\n' "$tool" >&2
        exit 1
    }
done

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

[[ -z $problem ]] || die 64 "$problem"
[[ -n $command ]] || die 64 "no command"
"do_$command"
