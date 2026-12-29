#!/usr/bin/env bash
# The settings: the only writer of
# ${XDG_CONFIG_HOME:-~/.config}/gamesnack/settings.json. The shell reads it
# (Settings.qml), as do scan.sh and artwork.sh.
#
# usage: settings.sh [--json] set        keys to change, as JSON on stdin
#        settings.sh [--json] check      whether "set" could write the file
#        settings.sh [--json] defaults   every key with its default
#
# "set" reads one JSON object from stdin, so that the key for SteamGridDB is
# never in an argument list:
#   - a key with null is removed, which is its default;
#   - in "sources" and "buttons" the entries are merged into those stored, an
#     entry with null or with its default is removed;
#   - everything else in the file is kept.
# If one value is bad, nothing is changed. A file which is not valid is never
# overwritten. A symlink is written through to its target. The file is 0600
# after every write.
#
#   output          string, not empty                                 "DP-2"
#   autoNavigation  true or false                                     true
#   onlineArtwork   true or false                                     true
#   steamGridDbKey  string; "" removes it                             ""
#   cardSize        number from 0.7 to 1.5                            1
#   selectedSize    number from 0.7 to 1.5                            as cardSize
#   outline         number from 0 to 2: the selected cover's ring      1
#   backdrop        number from 0 to 1                                0.5
#   animations      true or false                                     true
#   design          "dms", "classic" or "modern"                      "dms"
#   light           "circle", "glow" or "still"                       "circle"
#   cardPosition    "bottom" or "top": where the row of covers is     "bottom"
#   sources         {launcher: true or false}                         all true
#   buttons         {button: action}, "" does nothing                 see "defaults"
# The d-pad is fixed, and a button each has to remain for "accept", "back" and
# "settings".
#
# --json prints one line on stdout:
#   {"ok": true, "warnings": [], ...}, with, by command:
#     set       "changed": whether the file was written
#     check     "writable", "reason": "" or why not
#     defaults  "defaults", "ranges", "designs", "lights", "positions", "actions", "fixed",
#               "required"
#   {"ok": false, "warnings": [], "error": {"status": N, "message": "", "key": ""}}
# "key" is "" unless one setting is at fault. No message holds a value. Errors
# also go to stderr.
#
# Exit status:
#    0  done
#    1  something cannot be read or written, or a tool is missing
#   64  usage
#   65  unusable input: not a JSON object, an unknown setting or a bad value
#   75  another change is still running
#   78  settings.json is not valid; nothing was changed, a copy was kept
#
# Environment: GAMESNACK_LOCK_WAIT (seconds, 10).

# No tracing: it would print the key.
set +x
set -euo pipefail
shopt -s nullglob
# Nothing written here is for others.
umask 077

config=${XDG_CONFIG_HOME-}
[[ $config == /* ]] || config=${HOME-}/.config
dir=$config/gamesnack
file=$dir/settings.json
max_patch=65536

json=0
pending=""

# Settings.qml holds the same rules.
# shellcheck disable=SC2016  # jq variables
schema='
def button_defaults: {up: "up", down: "down", left: "left", right: "right",
  lb: "previousCategory", rb: "nextCategory", a: "accept", b: "back", x: "details", y: "favorite",
  start: "settings", guide: "nav", back: ""};
def actions: ["up", "down", "left", "right", "previousCategory", "nextCategory", "accept", "back",
  "details", "favorite", "settings", "nav", ""];
def fixed: ["up", "down", "left", "right"];
def required: ["accept", "back", "settings"];
def ranges: {cardSize: [0.7, 1.5], selectedSize: [0.7, 1.5], outline: [0, 2], backdrop: [0, 1]};
def designs: ["dms", "classic", "modern"];
def lights: ["circle", "glow", "still"];
def positions: ["bottom", "top"];
def defaults: {output: "DP-2", autoNavigation: true, onlineArtwork: true, steamGridDbKey: "",
  cardSize: 1, selectedSize: null, cardPosition: "bottom", outline: 1, backdrop: 0.5, animations: true,
  design: "dms",
  light: "circle", sources: {}, buttons: button_defaults};

def trimmed: gsub("\\A\\s+|\\s+\\z"; "");
def source_name: test("\\A[a-z0-9][a-z0-9_-]*\\z");
# An entry of "buttons" which may stand.
def button_entry($name; $action):
  button_defaults as $known
  | ($known | has($name)) and ($action | type == "string") and any(actions[]; . == $action)
    and ((fixed | index($name)) == null or $action == $known[$name]);
def unreachable: (button_defaults + .) as $map | [required[] | select(. as $a | all($map[]; . != $a))];
def within($range): type == "number" and . >= $range[0] and . <= $range[1];
def valid($key):
  if $key == "output" then type == "string" and . != ""
  elif $key == "autoNavigation" or $key == "onlineArtwork" or $key == "animations" then type == "boolean"
  elif $key == "steamGridDbKey" then type == "string" and (trimmed | test("\\A[A-Za-z0-9._~+/=-]{0,200}\\z"))
  elif $key == "design" then . as $value | any(designs[]; . == $value)
  elif $key == "light" then . as $value | any(lights[]; . == $value)
  elif $key == "cardPosition" then . as $value | any(positions[]; . == $value)
  elif ranges | has($key) then within(ranges[$key])
  elif $key == "sources" then
    type == "object" and all(to_entries[]; (.key | source_name) and (.value | type == "boolean"))
  else
    type == "object" and all(to_entries[]; button_entry(.key; .value)) and unreachable == []
  end;
'

# Input: the stored settings, then the change. Output: {status, message, key} or
# {doc, changed}.
# shellcheck disable=SC2016  # jq variables
merge='
def fail($key; $message): {status: 65, key: $key, message: $message};
def expected($key):
  if $key == "output" then "output must be a string which is not empty"
  elif $key == "steamGridDbKey" then "steamGridDbKey is not a key"
  elif ranges | has($key) then "\($key) must be a number from \(ranges[$key][0]) to \(ranges[$key][1])"
  elif $key == "design" then "design must be \(designs[:-1] | join(", ")) or \(designs | last)"
  elif $key == "light" then "light must be \(lights[:-1] | join(", ")) or \(lights | last)"
  elif $key == "cardPosition" then "cardPosition must be \(positions | join(" or "))"
  elif $key == "sources" then "sources must give true, false or null for launchers"
  elif $key == "buttons" then "buttons must give an action for buttons other than the d-pad"
  else "\($key) must be true or false" end;
# Whether a value of the change can be taken; the merged map is checked later.
def acceptable($key):
  if . == null then true
  elif $key == "sources" then
    type == "object" and all(to_entries[]; (.key | source_name) and (.value | . == null or type == "boolean"))
  elif $key == "buttons" then
    type == "object" and all(to_entries[]; .key as $name | .value as $action
      | if $action == null then button_defaults | has($name) else button_entry($name; $action) end)
  else valid($key) end;
def entry_default($key; $name): if $key == "sources" then true else button_defaults[$name] end;
def put($key; $value):
  if $value == null then del(.[$key])
  elif $key == "sources" or $key == "buttons" then
    # What is stored but not valid has no effect, and would keep the change
    # from having one.
    (if has($key) and (.[$key] | valid($key)) then .[$key] else {} end) as $base
    | (reduce ($value | to_entries[]) as $entry ($base;
        if $entry.value == null or $entry.value == entry_default($key; $entry.key) then del(.[$entry.key])
        else .[$entry.key] = $entry.value end)) as $next
    | if $next == {} then del(.[$key]) else .[$key] = $next end
  elif $key == "steamGridDbKey" then
    ($value | trimmed) as $text | if $text == "" then del(.[$key]) else .[$key] = $text end
  else .[$key] = $value end;

# What "glow" has replaced is read as that.
(input | if .light == "pulse" or .light == "breathe" then .light = "glow" else . end) as $stored
| input as $change
| ($change | to_entries) as $entries
| [$entries[] | select(.key as $k | defaults | has($k) | not)] as $unknown
| [$entries[] | select(.key as $k | (defaults | has($k)) and (.value | acceptable($k) | not)) | .key] as $bad
| if $unknown != [] then fail(""; "unknown setting in the change")
  elif $bad != [] then fail($bad[0]; expected($bad[0]))
  else
    (reduce $entries[] as $entry ($stored; put($entry.key; $entry.value))) as $doc
    | ($change.buttons != null and ($doc.buttons // {} | unreachable) != []) as $stuck
    | if $stuck then
        fail("buttons"; "no button would be left for \($doc.buttons | unreachable | join(" and "))")
      else {doc: $doc, changed: ($doc != $stored)} end
  end
'

# respond OK JQ_ARGS... FILTER: the one line of --json.
respond() {
    local ok=$1
    shift
    jq -nc --argjson ok "$ok" "${@:1:$#-1}" "{ok: \$ok, warnings: []} + (${!#})"
}

# die STATUS MESSAGE [KEY]. Not to be called in a subshell.
die() {
    printf 'gamesnack settings: %s\n' "$2" >&2
    if ((json)); then
        respond false --argjson status "$1" --arg message "$2" --arg key "${3-}" \
            '{error: {status: $status, message: $message, key: $key}}'
    fi
    exit "$1"
}

usage() {
    echo "usage: settings.sh [--json] set|check|defaults   (set: a JSON object on stdin)"
}

# Where the file really is. Fails if a link leads nowhere.
resolve() {
    if [[ -L $file ]]; then
        readlink -f -- "$file"
    else
        printf '%s\n' "$file"
    fi
}

# Prints the stored settings as one JSON object. Fails if the file is not one.
# jq's messages could quote the file, and with it the key.
stored() {
    if [[ ! -e $file ]]; then
        echo '{}'
        return
    fi
    jq -cn '[inputs] | if length == 0 then {} elif length == 1 and (.[0] | type) == "object" then .[0]
        else halt_error(1) end' "$file" 2>/dev/null
}

# Copies a damaged settings.json aside, once, and gives up.
keep_corrupt() {
    local copy backup="" stamp
    for copy in "$file".corrupt-*; do
        ! cmp -s -- "$copy" "$file" || {
            backup=$copy
            break
        }
    done
    if [[ -z $backup ]]; then
        printf -v stamp '%(%Y%m%d-%H%M%S)T' -1
        backup=$file.corrupt-$stamp
        [[ ! -e $backup ]] || backup+=-$$
        cp -- "$file" "$backup" 2>/dev/null || die 1 "$file is not valid, and no copy can be written to $backup"
    fi
    die 78 "$file is not valid. Nothing was changed. A copy is in $backup. Repair settings.json, or delete it to start over."
}

# Why the file cannot be written, or nothing.
obstacle() {
    local target parent
    [[ ! -e $file || (-f $file && -r $file) ]] || {
        printf 'cannot read %s' "$file"
        return
    }
    target=$(resolve) || {
        printf 'the link %s leads nowhere' "$file"
        return
    }
    if [[ -e $target && ! -w $target ]]; then
        printf '%s is read-only' "$target"
        return
    fi
    parent=${target%/*}
    # Directories which are missing are made.
    while [[ ! -e $parent && $parent == */* ]]; do
        parent=${parent%/*}
    done
    [[ -d ${parent:-/} && -w ${parent:-/} ]] || printf 'cannot write in %s' "${parent:-/}"
}

do_set() {
    local change current result status target reason
    change=$(head -c $((max_patch + 1)))
    ((${#change} <= max_patch)) || die 65 "the change on standard input is too large"
    printf '%s' "$change" | jq -ne '[inputs] | length == 1 and (.[0] | type) == "object"' >/dev/null 2>&1 ||
        die 65 "standard input is not a JSON object"

    mkdir -p -m 700 -- "$dir" 2>/dev/null || die 1 "cannot create $dir"
    # The lock is on the directory, so there is no lock file.
    exec 9<"$dir"
    flock -w "${GAMESNACK_LOCK_WAIT:-10}" 9 || die 75 "another change is still running"

    [[ ! -e $file || (-f $file && -r $file) ]] || die 1 "cannot read $file"
    target=$(resolve) || die 1 "the link $file leads nowhere, nothing was changed"
    # Left by a run that was killed.
    rm -f -- "${dir:?}"/.gamesnack-settings.?????? "${target%/*}"/.gamesnack-settings.??????
    current=$(stored) || keep_corrupt

    result=$({
        printf '%s\n' "$current"
        printf '%s\n' "$change"
    } | jq -nc "$schema$merge" 2>/dev/null) || die 1 "cannot merge the change"
    status=$(printf '%s' "$result" | jq -r '.status // 0')
    ((status == 0)) ||
        die "$status" "$(printf '%s' "$result" | jq -r .message)" "$(printf '%s' "$result" | jq -r .key)"

    if [[ $(printf '%s' "$result" | jq .changed) != true ]]; then
        answer false "nothing to change"
        return
    fi
    reason=$(obstacle)
    [[ -z $reason ]] || die 1 "$reason, nothing was changed"
    # Renamed into place, so that no one ever reads half a file. mktemp makes it
    # 0600.
    pending=$(mktemp "${target%/*}/.gamesnack-settings.XXXXXX" 2>/dev/null) ||
        die 1 "cannot write in ${target%/*}"
    printf '%s' "$result" | jq .doc >"$pending" || die 1 "cannot write $target"
    sync -- "$pending" 2>/dev/null || true
    mv -fT -- "$pending" "$target" || die 1 "cannot write $target"
    pending=""
    answer true saved
}

# answer CHANGED TEXT
answer() {
    if ((json)); then
        respond true --argjson changed "$1" '{changed: $changed}'
    else
        printf 'gamesnack settings: %s\n' "$2"
    fi
}

do_check() {
    local reason
    reason=$(obstacle)
    [[ -n $reason ]] || stored >/dev/null || reason="$file is not valid"
    if ((json)); then
        respond true --arg reason "$reason" '{writable: ($reason == ""), reason: $reason}'
    elif [[ -z $reason ]]; then
        printf 'gamesnack settings: %s can be written\n' "$file"
    else
        printf 'gamesnack settings: %s\n' "$reason"
    fi
}

do_defaults() {
    if ((json)); then
        respond true "$schema{defaults: defaults, ranges: ranges, designs: designs, lights: lights, positions: positions, actions: actions, fixed: fixed, required: required}"
    else
        jq -n "$schema defaults"
    fi
}

cleanup() {
    [[ -z $pending ]] || rm -f -- "${pending:?}"
}

# Messages never repeat an argument: it could be a key given by mistake.
command=""
problem=""
for argument; do
    case $argument in
        --json) json=1 ;;
        -h | --help)
            usage
            exit 0
            ;;
        set | check | defaults)
            [[ -z $command ]] || problem="more than one command"
            command=$argument
            ;;
        *) problem="unexpected argument (\"set\" reads the change from standard input)" ;;
    esac
done

for tool in jq flock cmp; do
    command -v "$tool" >/dev/null || {
        printf 'gamesnack settings: %s not found\n' "$tool" >&2
        exit 1
    }
done

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

[[ -z $problem ]] || die 64 "$problem"
[[ -n $command ]] || {
    ((json)) || usage >&2
    die 64 "no command"
}
"do_$command"
