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
#        hotkeys.sh [--json] uninstall  empty the file, for install.sh
#
# Actions: "toggle" (show or hide), "nav" (keyboard navigation), "settings".
# Standard input is one JSON object:
#   check   {"action": A, "press": {"key": Qt::Key, "scan": scan code,
#                                   "mods": Qt::KeyboardModifiers}}
#   set     {"action": A, "key": "Super+Shift+G", "include": true}
#   remove  {"action": A}
# "include": true allows "set" to add the include line to the compositor's
# config, which it needs once. The user is asked first.
#
# What is in the file is made of the three actions, this program's own path and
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
# GAMESNACK_COMPOSITOR ("niri" or anything else) and GAMESNACK_LOCK_WAIT
# (seconds, 10).
set -euo pipefail
shopt -s nullglob
export LC_ALL=C.UTF-8

root=$(dirname -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")")
config_home=${XDG_CONFIG_HOME-}
[[ $config_home == /* ]] || config_home=${HOME-}/.config
actions=(toggle nav settings)
max_input=4096
json=0
# Temporary files, removed however this ends.
pending=()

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
# All that knows niri is here. Another compositor needs: the paths, what is
# bound already, the file with our binds, the include line and a check.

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

compositor() {
    local name=${GAMESNACK_COMPOSITOR-}
    if [[ -z $name ]]; then
        if [[ -n ${NIRI_SOCKET-} || :${XDG_CURRENT_DESKTOP-}: == *:niri:* ]]; then
            name=niri
        else
            name=other
        fi
    fi
    printf '%s' "$name"
}

niri_paths() {
    config=${NIRI_CONFIG-}
    [[ -n $config ]] || config=$config_home/niri/config.kdl
    [[ $config == /* ]] || config=$PWD/$config
    config_dir=${config%/*}
    # Includes are found beside the path given, not beside what it links to.
    ours=$config_dir/gamesnack.kdl
    include_line='include "gamesnack.kdl"'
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
            bind) bound+=("$value"$'\t'"$what") ;;
        esac
    done <<<"$output"
}

read_config() {
    included=0
    bound=()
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
            alt | shift | iso_level3_shift | iso_level5_shift) mods+=("$part") ;;
            page_up) key=prior ;;
            page_down) key=next ;;
            *) key=$part ;;
        esac
    done
    printf '%s+%s' "$(printf '%s\n' "${mods[@]}" | sort -u | tr '\n' +)" "$key"
}

# taken_by COMBINATION: what the user's own config has it do, or nothing.
taken_by() {
    local want entry
    want=$(normal "$1")
    for entry in "${bound[@]}"; do
        [[ $(normal "${entry%%$'\t'*}") != "$want" ]] || {
            printf '%s' "${entry#*$'\t'}"
            return
        }
    done
}

# Fills "hotkey" with what our file binds.
read_ours() {
    local type value what action
    hotkey=([toggle]="" [nav]="" [settings]="")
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
        nav) echo "GameSnack keyboard navigation" ;;
        settings) echo "Open GameSnack's settings" ;;
    esac
}

# Our file, from "hotkey".
written() {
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

# Where a change of the config goes, and whether it can be made.
writable_config() {
    [[ -e $config || -L $config ]] || die 1 "niri's config $config is not there"
    target=$(readlink -e -- "$config") || die 1 "the link $config leads nowhere"
    [[ -f $target && -r $target ]] || die 1 "cannot read $config"
    local what=$target
    [[ $target == "$config" ]] || what="$target, to which $config links,"
    [[ -w $target && -w ${target%/*} ]] || die 1 "$what is not writable. Add the line $include_line to it yourself."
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

# apply ALLOW_INCLUDE: writes "hotkey" to our file, and the include line to
# the config if it is not there and that is allowed. Both are checked together
# by niri before either takes its place.
apply() {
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
    written >"$fresh" || die 1 "cannot write $fresh"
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
}

lock() {
    [[ -d $config_dir ]] || die 1 "niri's config $config is not there"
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
        toggle | nav | settings) ;;
        *) die 65 "unknown action" ;;
    esac
}

supported() {
    [[ $(compositor) == niri ]] ||
        die 69 "GameSnack can set hotkeys for niri only. Bind the command yourself."
    niri_paths
}

# Why nothing can be set, or nothing.
obstacle() {
    if [[ ! -f $config || ! -r $config ]]; then
        printf "niri's config %s is not there" "$config"
    elif [[ ! -w $config_dir ]]; then
        printf 'cannot write in %s' "$config_dir"
    fi
}

# state: the answer of "status", and of what changes something.
state() {
    local action name problem="" taken list=()
    name=$(compositor)
    declare -A hotkey=([toggle]="" [nav]="" [settings]="")
    local included=0 config="" ours="" config_dir="" include_line=""
    if [[ $name == niri ]]; then
        niri_paths
        read_config
        read_ours
        problem=$(obstacle)
    fi
    for action in "${actions[@]}"; do
        taken=""
        [[ -z ${hotkey[$action]} ]] || taken=$(taken_by "${hotkey[$action]}")
        list+=("$action" "${hotkey[$action]}" "$([[ -z ${hotkey[$action]} ]] || label "${hotkey[$action]}")" "$taken")
    done
    if ((json)); then
        respond --arg compositor "$name" --arg problem "$problem" --arg config "$config" --arg file "$ours" \
            --arg line "$include_line" --argjson included "$included" --arg command "$(command_path)" \
            '{ok: true, compositor: $compositor, supported: ($compositor == "niri"), problem: $problem,
              config: $config, file: $file, line: $line, included: ($included == 1), command: $command,
              binds: ([$ARGS.positional | range(0; length; 4) as $i | .[$i:$i + 4]
                  | {key: .[0], value: {key: .[1], label: .[2], taken: .[3]}}] | from_entries)}' \
            --args "${list[@]}"
    else
        [[ $name == niri ]] || printf 'compositor: not supported, bind the commands yourself\n'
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
    taken=$(taken_by "$1")
    [[ -z $taken ]] || die 65 "$(label "$1") is taken in niri's config: ${taken:0:80}"
}

do_check() {
    local key
    read_input
    supported
    key=$(printf '%s' "$input" | jq -r "$keys"'.press
        | if ([.key, .scan, .mods] | all(type == "number" and . == floor)) | not then ""
          else key_name as $name | if $name == "" then "" else combination($name) end end' 2>/dev/null) ||
        die 65 "that is not a key press"
    [[ -n $key ]] || die 65 "That key cannot be used here. Bind it in niri's config yourself."
    declare -A hotkey=()
    read_config
    read_ours
    refuse_key "$key"
    if ((!included)); then
        writable_config
    fi
    if ((json)); then
        respond --arg key "$key" --arg label "$(label "$key")" --argjson needs "$((!included))" \
            --arg config "$config" --arg file "$ours" --arg line "$include_line" --arg backup "$(backup_name)" \
            '{ok: true, key: $key, label: $label, needsInclude: ($needs == 1), config: $config, file: $file,
              line: $line, backup: $backup}'
    else
        printf '%s\n' "$key"
    fi
}

do_set() {
    local key allow
    read_input
    key=$(printf '%s' "$input" | jq -r '.key | strings')
    allow=$(printf '%s' "$input" | jq -r 'if .include == true then 1 else 0 end')
    supported
    lock
    declare -A hotkey=()
    read_config
    read_ours
    # Also keeps anything but a combination out of the file.
    [[ $key =~ ^[A-Za-z0-9_+]{1,60}$ ]] || die 65 "That is not a combination GameSnack knows."
    refuse_key "$key"
    hotkey[$action]=$key
    apply "$allow"
    state
}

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
            apply 0
        else
            written >"$ours" || die 1 "cannot write $ours"
        fi
    fi
    state
}

# The file stays while the config includes it, empty of binds: a missing one
# would break niri's config, which is not edited here.
do_uninstall() {
    local kept=0
    niri_paths
    if [[ -e $ours ]]; then
        lock
        read_config
        if ((included)); then
            declare -A hotkey=([toggle]="" [nav]="" [settings]="")
            written >"$ours" || die 1 "cannot write $ours"
            kept=1
        else
            rm -f -- "$ours" || die 1 "cannot remove $ours"
        fi
    fi
    if ((json)); then
        respond --argjson kept "$kept" '{ok: true, kept: ($kept == 1)}'
    elif ((kept)); then
        printf 'hotkeys removed. %s is left empty, as %s includes it:\n' "$ours" "$config"
        printf 'to remove it, delete the line %s there first, then the file.\n' "$include_line"
    fi
}

command=""
problem=""
for argument; do
    case $argument in
        --json) json=1 ;;
        status | check | set | remove | uninstall)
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
