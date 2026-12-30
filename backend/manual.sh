#!/usr/bin/env bash
# Manual games and art overrides: the only writer of
# ${XDG_DATA_HOME:-~/.local/share}/gamesnack/games.json (see lib/games.sh).
# A scan is needed afterwards for a change to show in the library.
#
# usage: manual.sh [--json] add --title T [--cover F | --icon I] [--hero F] [--logo F] -- COMMAND [ARGS...]
#        manual.sh [--json] add --desktop FILE_OR_ID [--title T] [--cover F | --icon I] [--hero F] [--logo F] [-- COMMAND [ARGS...]]
#        manual.sh [--json] edit ID [--title T] [--cover F | --icon I] [--hero F] [--logo F] [-- COMMAND [ARGS...]]
#        manual.sh [--json] remove ID
#        manual.sh [--json] list
#        manual.sh [--json] art ID cover|hero|logo FILE
#        manual.sh [--json] art ID cover|hero|logo --clear
#        manual.sh [--json] art ID cover --icon I
#        manual.sh [--json] desktop FILE_OR_ID
#
# ID is "manual:..." for edit and remove, and any id of the library for art. An
# empty F ("") means no image. Images are PNG, JPEG or WebP up to 30 MiB, and are
# copied to .../gamesnack/artwork/manual/.
#
# --icon makes a cover of an icon: I is an image file (also SVG) or the name of
# an icon, which is looked for in the current theme, in hicolor and in pixmaps,
# the largest one. With ImageMagick it is set in the middle of a 600x900 cover,
# without it used as it is. An SVG needs rsvg-convert or ImageMagick.
#
# desktop adds nothing: it says what "add --desktop" would.
#
# A desktop entry is started with "gio launch FILE", which follows later changes
# of the entry and handles its Exec, Path and Terminal keys.
#
# --json prints one line on stdout:
#   {"ok": true, "warnings": [], ...}, with, by command:
#     add, edit  "game": {id, title, command, cover, hero, logo}
#     remove     "id"
#     list       "games": [...], "art": {ID: {KIND: path}}
#     art        "id", "art": {cover, hero, logo}, "" where nothing is set
#     desktop    "title", "command", "icon" (a file, "" if none is found),
#                "iconName" (as the entry has it)
#   {"ok": false, "warnings": [], "error": {"status": N, "message": ""}}
# Warnings and errors also go to stderr.
#
# Exit status:
#    0  done
#    1  something cannot be read or written, or a tool is missing
#   64  usage
#   65  unusable input: not an image, too large, a desktop entry that cannot be
#       used, text that is not UTF-8
#   66  no such game, file or desktop entry
#   75  another change is still running
#   78  games.json is not valid; nothing was changed, a copy was kept
#
# Environment: GAMESNACK_LOCK_WAIT (seconds, 10), GAMESNACK_FLATPAK_DIR
# (/var/lib/flatpak).
set -euo pipefail
shopt -s nullglob
umask 077

here=$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")
# shellcheck source=lib/games.sh
source "$here/lib/games.sh"

max_image=$((30 * 1024 * 1024))
# A smaller icon does not make a cover.
min_icon=256

json=0
answered=0
warnings=()
work=""
pending=""
locked=0

usage() {
    sed -n 's/^# usage: /usage: /p; s/^#        manual/       manual/p' "${BASH_SOURCE[0]}"
}

warn() {
    printf 'gamesnack manual: %s\n' "$1" >&2
    warnings+=("$1")
}

# respond OK [JQ_ARGS...] FILTER: the line of --json, with what FILTER adds.
respond() {
    local ok=$1
    shift
    answered=1
    jq -cn --argjson ok "$ok" \
        --rawfile warned <(((${#warnings[@]} == 0)) || printf '%s\0' "${warnings[@]}") \
        "${@:1:$#-1}" "{ok: \$ok, warnings: (\$warned | split(\"\\u0000\") | map(select(. != \"\")))} + (${*: -1})"
}

# die STATUS MESSAGE. Not to be called in a subshell.
die() {
    printf 'gamesnack manual: %s\n' "$2" >&2
    if ((json)); then
        respond false --argjson status "$1" --arg message "$2" \
            '{error: {status: $status, message: $message}}'
    fi
    exit "$1"
}

# ---------------------------------------------------------------- the file

lock() {
    mkdir -p -- "$games_dir" || die 1 "cannot create $games_dir"
    # The lock is on the directory, so there is no lock file.
    exec 9<"$games_dir"
    flock -w "${GAMESNACK_LOCK_WAIT:-10}" 9 || die 75 "another change is still running"
    locked=1
    # Left by a run that was killed.
    rm -f -- "${games_dir:?}"/.games.?????? "${games_art:?}"/.art.??????
}

# Copies a damaged games.json aside, once, and gives up.
keep_corrupt() {
    local copy backup="" stamp
    for copy in "$games_file".corrupt-*; do
        ! cmp -s -- "$copy" "$games_file" || {
            backup=$copy
            break
        }
    done
    if [[ -z $backup ]]; then
        printf -v stamp '%(%Y%m%d-%H%M%S)T' -1
        backup=$games_file.corrupt-$stamp
        [[ ! -e $backup ]] || backup+=-$$
        cp -- "$games_file" "$backup" || die 1 "$games_file is not valid, and no copy can be written to $backup"
    fi
    die 78 "$games_file is not valid. Nothing was changed, as starting over would drop every manual game and its art. A copy is in $backup. Repair games.json, or delete it to start over."
}

# Reads games.json into $work/store.
load() {
    if [[ ! -e $games_file && ! -L $games_file ]]; then
        printf '{"version": 1, "games": [], "art": {}}\n' >"$work/store"
        return
    fi
    [[ -f $games_file && -r $games_file ]] || die 1 "cannot read $games_file"
    games_read "$games_file" >"$work/store" || keep_corrupt
}

# change JQ_ARGS... FILTER: rewrites $work/store.
change() {
    jq "$@" "$work/store" >"$work/store.new"
    mv -f -- "$work/store.new" "$work/store"
}

# Renamed into place, so that a scan never reads half a file.
save() {
    local target=$games_file
    [[ ! -L $games_file ]] || target=$(readlink -f -- "$games_file")
    pending=$(mktemp "${target%/*}/.games.XXXXXX") || die 1 "cannot write in ${target%/*}"
    cat -- "$work/store" >"$pending" || die 1 "cannot write $target"
    mv -fT -- "$pending" "$target" || die 1 "cannot write $target"
    pending=""
}

# Removes the copies that games.json does not name. Only with a file that can be
# read: nothing is known otherwise.
remove_unused_art() {
    local file name used
    local -A keep=()
    [[ -f $games_file && -d $games_art ]] || return 0
    games_read "$games_file" >"$work/used" || return 0
    used=$(jq -r '(.games[] | .cover, .hero, .logo), .art[][] | split("/") | last // empty' \
        "$work/used") || return 0
    while IFS= read -r name; do
        [[ -z $name ]] || keep[$name]=1
    done <<<"$used"
    for file in "$games_art"/*; do
        name=${file##*/}
        [[ ! $name =~ ^[0-9a-f]{64}\.(png|jpg|webp)$ || -n ${keep[$name]-} ]] || rm -f -- "$file"
    done
}

cleanup() {
    local status=$?
    [[ -z $pending ]] || rm -f -- "${pending:?}"
    if ((locked)); then
        rm -f -- "${games_art:?}"/.art.??????
        [[ -z $work ]] || remove_unused_art || true
    fi
    [[ -z $work ]] || rm -rf -- "${work:?}"
    if ((json && !answered && status)); then
        printf '{"ok":false,"warnings":[],"error":{"status":%d,"message":"failed, see stderr"}}\n' "$status"
    fi
}

# ---------------------------------------------------------------- images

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

# image_size FILE TYPE: prints "width height"; fails if it cannot tell.
image_size() {
    head -c $((512 * 1024)) -- "$1" | od -An -v -tu1 | awk -v type="$2" '
        { for (i = 1; i <= NF; i++) b[n++] = $i + 0 }
        function be(at, len,    v, i) { for (i = 0; i < len; i++) v = v * 256 + b[at + i]; return v }
        function le(at, len,    v, i) { for (i = len - 1; i >= 0; i--) v = v * 256 + b[at + i]; return v }
        function found(w, h) { if (w > 0 && h > 0) { print w, h; ok = 1 } }
        function jpeg(    at, m) {
            for (at = 2; at + 9 <= n; ) {
                if (b[at] != 255) return
                m = b[at + 1]
                if (m == 255) { at++; continue }
                if (m >= 192 && m <= 207 && m != 196 && m != 200 && m != 204) {
                    found(be(at + 7, 2), be(at + 5, 2))
                    return
                }
                if (m == 1 || (m >= 208 && m <= 217)) at += 2
                else at += 2 + be(at + 2, 2)
            }
        }
        END {
            if (type == "png" && n >= 24) found(be(16, 4), be(20, 4))
            if (type == "webp" && n >= 30) {
                if (b[15] == 88) found(le(24, 3) + 1, le(27, 3) + 1)           # VP8X
                if (b[15] == 32) found(le(26, 2) % 16384, le(28, 2) % 16384)   # "VP8 "
                if (b[15] == 76) {                                             # VP8L
                    v = le(21, 4)
                    found(v % 16384 + 1, int(v / 16384) % 16384 + 1)
                }
            }
            if (type == "jpg") jpeg()
            exit !ok
        }'
}

# Copies an image to the store and sets art_path to the copy. The name is the
# hash of the content, so that another image has another path.
store_art() {
    local source=$1 part size ext sum
    [[ $source == /* ]] || source=$PWD/$source
    [[ -e $source ]] || die 66 "no such file: $1"
    [[ -f $source ]] || die 65 "not a file: $1"
    [[ -r $source ]] || die 1 "cannot read $1"
    mkdir -p -- "$games_art" || die 1 "cannot create $games_art"
    part=$(mktemp "$games_art/.art.XXXXXX") || die 1 "cannot write in $games_art"
    head -c $((max_image + 1)) -- "$source" >"$part" || die 1 "cannot copy $1"
    size=$(stat -c %s -- "$part")
    ((size <= max_image)) || die 65 "larger than 30 MiB: $1"
    ext=$(image_type "$part") || die 65 "not a PNG, JPEG or WebP image: $1"
    sum=$(sha256sum <"$part")
    art_path=$games_art/${sum%% *}.$ext
    mv -fT -- "$part" "$art_path" || die 1 "cannot write $art_path"
}

# art_value FILE: sets art_path, "" for an empty FILE.
art_value() {
    art_path=""
    [[ -z $1 ]] || store_art "$1"
}

# ---------------------------------------------------------------- desktop entries

# Sets dirs to the data directories, the user's first.
data_dirs() {
    local data=${XDG_DATA_HOME-}
    [[ $data == /* ]] || data=$HOME/.local/share
    IFS=: read -r -d '' -a dirs < <(printf '%s:%s:%s:%s\0' "$data" \
        "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}" "$data/flatpak/exports/share" \
        "${GAMESNACK_FLATPAK_DIR:-/var/lib/flatpak}/exports/share") || true
}

# find_desktop FILE_OR_ID: sets desktop_file.
find_desktop() {
    local arg=$1 dirs dir id candidate file names=()
    if [[ $arg == */* ]]; then
        [[ -f $arg ]] || die 66 "no such desktop file: $arg"
        desktop_file=$arg
        [[ $arg == /* ]] || desktop_file=$PWD/${arg#./}
        return
    fi
    [[ -n $arg ]] || die 64 "--desktop needs a file or an id"
    [[ $arg != *.desktop ]] || names+=("$arg")
    # An id may itself end in ".desktop", such as org.telegram.desktop.
    names+=("$arg.desktop")

    data_dirs
    for dir in "${dirs[@]}"; do
        [[ $dir == /* ]] || continue
        dir=${dir%/}/applications
        [[ -d $dir ]] || continue
        for id in "${names[@]}"; do
            if [[ -f $dir/$id ]]; then
                desktop_file=$dir/$id
                return
            fi
        done
        # In a subdirectory "a/b.desktop" has the id "a-b.desktop".
        while IFS= read -r -d '' file; do
            candidate=${file#"$dir"/}
            candidate=${candidate//\//-}
            for id in "${names[@]}"; do
                if [[ $candidate == "$id" ]]; then
                    desktop_file=$file
                    return
                fi
            done
        done < <(find -L "$dir" -mindepth 2 -type f -name '*.desktop' -print0 2>/dev/null)
    done
    if [[ -f $arg ]]; then
        desktop_file=$PWD/$arg
        return
    fi
    die 66 "no desktop entry: $arg"
}

# Sets entry[KEY] from the [Desktop Entry] group of desktop_file, "Name" in the
# language of the messages.
read_desktop() {
    local locale=${LC_ALL:-${LC_MESSAGES:-${LANG-}}} modifier="" base lang key value
    local wanted=()
    [[ $locale != *@* ]] || modifier=@${locale#*@}
    base=${locale%%@*}
    base=${base%%.*}
    lang=${base%%_*}
    [[ -z $modifier ]] || wanted+=("$base$modifier")
    wanted+=("$base")
    [[ -z $modifier ]] || wanted+=("$lang$modifier")
    wanted+=("$lang")

    [[ -r $desktop_file ]] || die 1 "cannot read $desktop_file"
    (($(stat -L -c %s -- "$desktop_file") <= 1024 * 1024)) || die 65 "too large for a desktop entry: $desktop_file"
    while IFS= read -r -d '' key && IFS= read -r -d '' value; do
        entry[$key]=$value
    done < <(LC_ALL=C WANTED="${wanted[*]}" awk '
        function unescape(s,    out, i, c) {
            for (i = 1; i <= length(s); i++) {
                c = substr(s, i, 1)
                if (c == "\\" && i < length(s)) {
                    c = substr(s, ++i, 1)
                    if (c == "s") c = " "
                    else if (c == "n") c = "\n"
                    else if (c == "t") c = "\t"
                    else if (c == "r") c = "\r"
                    else if (c != "\\") c = "\\" c
                }
                out = out c
            }
            return out
        }
        { sub(/\r$/, "") }
        /^\[/ { inside = /^\[Desktop Entry\][ \t]*$/; next }
        inside && !/^[ \t]*#/ && (i = index($0, "=")) {
            key = substr($0, 1, i - 1)
            sub(/[ \t]+$/, "", key)
            value = substr($0, i + 1)
            sub(/^[ \t]+/, "", value)
            if (!(key in found)) found[key] = unescape(value)
        }
        END {
            n = split(ENVIRON["WANTED"], wanted, " ")
            for (i = 1; i <= n; i++) {
                key = "Name[" wanted[i] "]"
                if (key in found) { found["Name"] = found[key]; break }
            }
            split("Name Type Exec Icon Hidden Terminal TryExec DBusActivatable", keys, " ")
            for (i in keys)
                if (keys[i] in found) printf "%s%c%s%c", keys[i], 0, found[keys[i]], 0
        }' "$desktop_file")
    [[ ${entry[Type]-} == Application ]] || die 65 "not a desktop entry of an application: $desktop_file"
    [[ ${entry[Hidden]-} != true ]] || die 65 "the desktop entry is marked as removed (Hidden=true): $desktop_file"
    [[ -n ${entry[Exec]-} || ${entry[DBusActivatable]-} == true ]] ||
        die 65 "the desktop entry has nothing to run (no Exec): $desktop_file"
}

# Sets art_path to a copy of the entry's icon, if it is a file large enough to
# serve as a cover, and to "" otherwise. An icon given by name is not looked up.
desktop_cover() {
    local icon=${entry[Icon]-} type size width height
    art_path=""
    [[ $icon == /* && -f $icon && -r $icon ]] || return 0
    (($(stat -L -c %s -- "$icon") <= max_image)) || return 0
    type=$(image_type "$icon") || return 0
    size=$(image_size "$icon" "$type") || return 0
    read -r width height <<<"$size"
    ((width >= min_icon && height >= min_icon)) || return 0
    store_art "$icon"
}

# ---------------------------------------------------------------- icons

image_magick() {
    command -v magick || command -v convert
}

# The icon theme of GTK, or nothing.
icon_theme() {
    local config=${XDG_CONFIG_HOME-} theme=""
    [[ $config == /* ]] || config=$HOME/.config
    [[ ! -r $config/gtk-3.0/settings.ini ]] ||
        theme=$(sed -n 's/^[ \t]*gtk-icon-theme-name[ \t]*=[ \t]*//p' "$config/gtk-3.0/settings.ini" | head -n 1)
    if [[ -z $theme ]] && command -v gsettings >/dev/null; then
        theme=$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null) || theme=""
        theme=${theme//\'/}
    fi
    [[ $theme == */* || $theme == .* ]] || printf '%s' "$theme"
}

# find_icon NAME: sets icon_file to the largest file of that name, or "". An SVG
# counts as largest if it can be converted.
find_icon() {
    local name=${1%.@(png|svg|xpm)} dirs dir theme file type size best=0 rank svg=0 magick=0
    local themes=() places=() found=()
    icon_file=""
    [[ -n $name && $name != */* && $name != *[\*\?\[]* ]] || return 0
    image_magick >/dev/null && magick=1
    ((!magick)) && ! command -v rsvg-convert >/dev/null || svg=1
    data_dirs
    theme=$(icon_theme)
    [[ -z $theme || $theme == hicolor ]] || themes+=("$theme")
    themes+=(hicolor)
    for theme in "${themes[@]}"; do
        places+=("$HOME/.icons/$theme")
        for dir in "${dirs[@]}"; do
            [[ $dir != /* ]] || places+=("${dir%/}/icons/$theme")
        done
    done
    for dir in "${dirs[@]}"; do
        [[ $dir != /* ]] || places+=("${dir%/}/pixmaps")
    done
    for dir in "${places[@]}"; do
        [[ -d $dir ]] || continue
        mapfile -d '' -t found < <(find -L "$dir" -type f \
            \( -name "$name.png" -o -name "$name.svg" -o -name "$name.xpm" \) -print0 2>/dev/null)
        for file in "${found[@]}"; do
            case $file in
                *.svg) rank=$((svg * 1000000)) ;;
                *.xpm) rank=$magick ;;
                *)
                    size=$(image_size "$file" png) || continue
                    rank=${size%% *}
                    ;;
            esac
            # An SVG which cannot be converted is better than nothing: it says
            # what is missing.
            if ((rank > best)) || [[ -z $icon_file ]]; then
                best=$rank
                icon_file=$file
            fi
        done
    done
}

# icon_cover NAME_OR_FILE: makes a cover of the icon, and sets art_path to it.
icon_cover() {
    local icon=$1 source type="" magick render
    [[ -n $icon ]] || die 64 "--icon needs a name or a file"
    if [[ $icon == */* ]]; then
        [[ -e $icon ]] || die 66 "no such file: $icon"
        [[ -f $icon && -r $icon ]] || die 65 "not a file which can be read: $icon"
        icon_file=$icon
    else
        find_icon "$icon"
        [[ -n $icon_file ]] || die 66 "no icon of that name: $icon"
    fi
    (($(stat -L -c %s -- "$icon_file") <= max_image)) || die 65 "larger than 30 MiB: $icon_file"
    magick=$(image_magick) || magick=""
    type=$(image_type "$icon_file") || type=${icon_file##*.}
    # A copy of a plain name: ImageMagick reads more into a name than the file.
    case ${type,,} in
        png | jpg | webp | xpm)
            source=$work/icon.${type,,}
            cp -- "$icon_file" "$source" || die 1 "cannot read $icon_file"
            ;;
        svg)
            source=$work/icon.png
            if command -v rsvg-convert >/dev/null; then
                rsvg-convert -w 512 -h 512 -a -o "$source" <"$icon_file" 2>/dev/null ||
                    die 65 "the SVG icon cannot be converted: $icon_file"
            elif [[ -n $magick ]]; then
                cp -- "$icon_file" "$work/icon.svg"
                "$magick" -background none -density 384 "svg:$work/icon.svg" -resize 512x512 "png:$source" 2>/dev/null ||
                    die 65 "the SVG icon cannot be converted: $icon_file"
            else
                die 1 "an SVG icon needs rsvg-convert or ImageMagick: $icon_file"
            fi
            type=png
            ;;
        *) die 65 "not an image which can be used as an icon: $icon_file" ;;
    esac
    if [[ -z $magick ]]; then
        [[ $type != xpm ]] || die 1 "an XPM icon needs ImageMagick: $icon_file"
        warn "ImageMagick is not installed, the icon is used as it is"
        store_art "$source"
        return
    fi
    # The icon in the middle, on itself blurred and darkened.
    render=("$magick" "(" "${type,,}:$source[0]" -background "#202028" -flatten
        -resize "60x90^" -gravity center -extent 60x90 -blur 0x8 -resize "600x900!" -modulate 60 ")"
        "(" "${type,,}:$source[0]" -resize 400x400 ")" -gravity center -composite -strip
        "png:$work/cover.png")
    "${render[@]}" 2>/dev/null || die 65 "the icon cannot be read: $icon_file"
    store_art "$work/cover.png"
}

# What "gio launch" would fail on later.
check_entry_program() {
    local exec=${entry[Exec]-} try=${entry[TryExec]-} program
    command -v gio >/dev/null || warn "gio is not installed, the game cannot be started"
    [[ -z $try ]] || type -P -- "$try" >/dev/null ||
        warn "TryExec of the desktop entry is not found, it will not start: $try"
    [[ -n $exec ]] || return 0
    if [[ $exec == \"* ]]; then
        program=${exec#\"}
        program=${program%%\"*}
    else
        program=${exec%% *}
    fi
    type -P -- "$program" >/dev/null || warn "the program of the desktop entry is not found: $program"
}

# ---------------------------------------------------------------- commands

# valid_text STRING...: all are UTF-8, which JSON needs.
valid_text() {
    cmp -s <(printf '%s\n' "$@") <(printf '%s\n' "$@" | jq -Rsj .) || die 65 "text is not valid UTF-8"
}

valid_title() {
    [[ $1 == *[![:space:]]* ]] || die 64 "the title is empty"
    valid_text "$1"
}

# Writes the command after "--" to $work/command, as JSON. It is run as it is,
# without a shell; only a relative path of the program is made absolute, as it
# would be looked up from wherever the game is started.
write_command() {
    ((${#command_args[@]})) && [[ -n ${command_args[0]} ]] || die 64 "no command after --"
    valid_text "${command_args[@]}"
    local program=${command_args[0]}
    if [[ $program == */* ]]; then
        [[ $program == /* ]] || command_args[0]=$PWD/${program#./}
        program=${command_args[0]}
        [[ -f $program && -x $program ]] || warn "no such program, saved anyway: $program"
    else
        type -P -- "$program" >/dev/null || warn "no such command, saved anyway: $program"
    fi
    printf '%s\0' "${command_args[@]}" | jq -Rs 'split("\u0000")[:-1]' >"$work/command"
}

# Fails unless $1 is a manual game of $work/store.
need_game() {
    jq -e --arg id "$1" 'any(.games[]; .id == $id)' "$work/store" >/dev/null ||
        die 66 "no manual game with the id: $1"
}

title_of() {
    jq -r --arg id "$1" '.games[] | select(.id == $id) | .title' "$work/store"
}

# Text on one line, for people.
shown() {
    printf '%s' "${1//[[:cntrl:]]/ }"
}

answer_game() {
    if ((json)); then
        respond true --arg id "$1" --slurpfile store "$work/store" \
            '{game: ($store[0].games[] | select(.id == $id) | {id, title, command, cover, hero, logo})}'
    else
        printf 'gamesnack manual: %s %s (%s)\n' "$2" "$1" "$(shown "$(title_of "$1")")"
    fi
}

do_desktop() {
    local desktop_file="" icon_file="" name
    local -A entry=()
    ((${#positional[@]} == 1)) || die 64 "desktop needs one file or id"
    find_desktop "${positional[0]}"
    read_desktop
    name=${entry[Icon]-}
    valid_text "$desktop_file" "${entry[Name]-}" "$name"
    check_entry_program
    if [[ $name == /* ]]; then
        [[ ! -f $name ]] || icon_file=$name
    else
        find_icon "$name"
    fi
    if ((json)); then
        respond true --arg title "${entry[Name]-}" --arg file "$desktop_file" \
            --arg icon "$icon_file" --arg name "$name" \
            '{title: $title, command: ["gio", "launch", $file], icon: $icon, iconName: $name}'
    else
        printf 'title\t%s\ncommand\tgio launch %s\nicon\t%s\n' "$(shown "${entry[Name]-}")" \
            "$(shown "$desktop_file")" "$(shown "$icon_file")"
    fi
}

do_add() {
    local title id kind desktop_file="" art_path=""
    local -A entry=() art=([cover]="" [hero]="" [logo]="")
    ((${#positional[@]} == 0)) || die 64 "unexpected argument: ${positional[0]}"
    if [[ -n ${option[desktop]+set} ]]; then
        find_desktop "${option[desktop]}"
        read_desktop
        title=${option[title]-${entry[Name]-}}
        [[ -n $title ]] || die 65 "the desktop entry has no Name, give --title"
        if ((!has_command)); then
            valid_text "$desktop_file"
            check_entry_program
            jq -n --arg file "$desktop_file" '["gio", "launch", $file]' >"$work/command"
        fi
    else
        [[ -n ${option[title]+set} ]] || die 64 "add needs --title or --desktop"
        ((has_command)) || die 64 "add needs a command after --"
        title=${option[title]}
    fi
    valid_title "$title"
    ((!has_command)) || write_command

    lock
    load
    for kind in cover hero logo; do
        if [[ $kind == cover && -n ${option[icon]+set} ]]; then
            icon_cover "${option[icon]}"
            art[cover]=$art_path
        elif [[ -n ${option[$kind]+set} ]]; then
            art_value "${option[$kind]}"
            art[$kind]=$art_path
        elif [[ $kind == cover && -n ${option[desktop]+set} ]]; then
            desktop_cover
            art[$kind]=$art_path
        fi
    done
    while :; do
        id=manual:$(od -An -v -N8 -tx1 /dev/urandom | tr -d ' \n')
        jq -e --arg id "$id" 'any(.games[]; .id == $id) or (.art | has($id))' "$work/store" >/dev/null || break
    done
    change --arg id "$id" --arg title "$title" --slurpfile command "$work/command" \
        --arg cover "${art[cover]}" --arg hero "${art[hero]}" --arg logo "${art[logo]}" \
        '.games += [{id: $id, title: $title, command: $command[0], cover: $cover, hero: $hero, logo: $logo}]'
    save
    answer_game "$id" added
}

do_edit() {
    local id kind art_path=""
    ((${#positional[@]} == 1)) || die 64 "edit needs one id"
    id=${positional[0]}
    ((${#option[@]} || has_command)) || die 64 "edit needs something to change"
    [[ -z ${option[title]+set} ]] || valid_title "${option[title]}"
    ((!has_command)) || write_command

    lock
    load
    need_game "$id"
    if [[ -n ${option[title]+set} ]]; then
        change --arg id "$id" --arg value "${option[title]}" '(.games[] | select(.id == $id)).title = $value'
    fi
    if ((has_command)); then
        change --arg id "$id" --slurpfile value "$work/command" '(.games[] | select(.id == $id)).command = $value[0]'
    fi
    for kind in cover hero logo; do
        if [[ $kind == cover && -n ${option[icon]+set} ]]; then
            icon_cover "${option[icon]}"
        else
            [[ -n ${option[$kind]+set} ]] || continue
            art_value "${option[$kind]}"
        fi
        change --arg id "$id" --arg kind "$kind" --arg value "$art_path" '(.games[] | select(.id == $id))[$kind] = $value'
    done
    save
    answer_game "$id" changed
}

do_remove() {
    local id title
    ((${#positional[@]} == 1)) || die 64 "remove needs one id"
    id=${positional[0]}
    lock
    load
    need_game "$id"
    title=$(title_of "$id")
    change --arg id "$id" '.games |= map(select(.id != $id)) | del(.art[$id])'
    save
    if ((json)); then
        respond true --arg id "$id" '{id: $id}'
    else
        printf 'gamesnack manual: removed %s (%s)\n' "$id" "$(shown "$title")"
    fi
}

do_list() {
    ((${#positional[@]} == 0)) || die 64 "unexpected argument: ${positional[0]}"
    load
    if ((json)); then
        respond true --slurpfile store "$work/store" \
            '{games: [$store[0].games[] | {id, title, command, cover, hero, logo}], art: $store[0].art}'
        return
    fi
    # One line each: ID, title, command; then the overrides.
    jq -r '
        def line: gsub("[[:cntrl:]]+"; " ");
        def word: if test("\\A[A-Za-z0-9_./:=@%+,-]+\\z") then . else tojson end;
        (.games[] | "\(.id)\t\(.title | line)\t\(.command | map(word) | join(" "))"),
        (.art | to_entries[] | .key as $id | .value | to_entries[]
         | "art\t\($id | line)\t\(.key)\t\(.value | line)")' "$work/store"
}

do_art() {
    local id kind file="" manual=0 art_path=""
    if [[ -n ${option[icon]+set} ]]; then
        [[ -z ${option[clear]+set} ]] || die 64 "--icon and --clear do not go together"
        ((${#positional[@]} == 2)) && [[ ${positional[1]} == cover ]] || die 64 "art --icon needs an id and cover"
    elif [[ -n ${option[clear]+set} ]]; then
        ((${#positional[@]} == 2)) || die 64 "art --clear needs an id and cover, hero or logo"
    else
        ((${#positional[@]} == 3)) || die 64 "art needs an id, cover, hero or logo, and a file or --clear"
        file=${positional[2]}
        [[ -n $file ]] || die 64 "no file given; use --clear to remove an image"
    fi
    id=${positional[0]}
    kind=${positional[1]}
    [[ $kind == cover || $kind == hero || $kind == logo ]] || die 64 "not cover, hero or logo: $kind"
    [[ $id =~ ^[a-z][a-z0-9_-]*:. ]] || die 64 "not a game id: $id"
    valid_text "$id"
    [[ $id != manual:* ]] || manual=1

    lock
    load
    ((!manual)) || need_game "$id"
    if [[ -n ${option[icon]+set} ]]; then
        icon_cover "${option[icon]}"
    else
        art_value "$file"
    fi
    # A manual game holds its own images.
    if ((manual)); then
        change --arg id "$id" --arg kind "$kind" --arg value "$art_path" '(.games[] | select(.id == $id))[$kind] = $value'
    elif [[ -n $art_path ]]; then
        change --arg id "$id" --arg kind "$kind" --arg value "$art_path" '.art[$id][$kind] = $value'
    else
        change --arg id "$id" --arg kind "$kind" 'del(.art[$id][$kind]?) | if .art[$id] == {} then del(.art[$id]) else . end'
    fi
    # Clearing without a file writes none.
    [[ -z $art_path && ! -e $games_file ]] || save
    if ((json)); then
        respond true --arg id "$id" --argjson manual "$manual" --slurpfile store "$work/store" '
            ($store[0] | if $manual == 1 then .games[] | select(.id == $id) else .art[$id] // {} end) as $art
            | {id: $id, art: {cover: ($art.cover // ""), hero: ($art.hero // ""), logo: ($art.logo // "")}}'
    elif [[ -n $art_path ]]; then
        printf 'gamesnack manual: %s set for %s\n' "$kind" "$(shown "$id")"
    else
        printf 'gamesnack manual: %s cleared for %s\n' "$kind" "$(shown "$id")"
    fi
}

# ---------------------------------------------------------------- arguments

command=""
positional=()
command_args=()
has_command=0
declare -A option=()
problem=""
help=0
# Everything is read before the first complaint, so that --json counts wherever
# it stands.
while (($#)); do
    case $1 in
        --)
            shift
            if [[ $command == add || $command == edit ]]; then
                has_command=1
                command_args=("$@")
            else
                positional+=("$@")
            fi
            break
            ;;
        --json) json=1 ;;
        -h | --help) help=1 ;;
        --title | --cover | --hero | --logo | --desktop | --icon)
            if (($# < 2)); then
                problem=${problem:-"$1 needs a value"}
            else
                option[${1#--}]=$2
                shift
            fi
            ;;
        --clear) option[clear]=1 ;;
        -?*) problem=${problem:-"unknown option: $1"} ;;
        *)
            if [[ -z $command ]]; then
                command=$1
            else
                positional+=("$1")
            fi
            ;;
    esac
    shift
done

if ((help)); then
    usage
    exit 0
fi

for tool in jq flock sha256sum od awk; do
    command -v "$tool" >/dev/null || {
        printf 'gamesnack manual: %s not found\n' "$tool" >&2
        exit 1
    }
done

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

case $command in
    add) allowed=" title cover hero logo desktop icon " ;;
    edit) allowed=" title cover hero logo icon " ;;
    remove | list | desktop) allowed=" " ;;
    art) allowed=" clear icon " ;;
    "")
        ((json)) || usage >&2
        die 64 "no command"
        ;;
    *)
        ((json)) || usage >&2
        die 64 "unknown command: $command"
        ;;
esac
[[ -z $problem ]] || die 64 "$problem"
for name in "${!option[@]}"; do
    [[ $allowed == *" $name "* ]] || die 64 "$command does not take --$name"
done
[[ -z ${option[icon]+set} || -z ${option[cover]+set} ]] || die 64 "--icon and --cover do not go together"

work=$(mktemp -d) || die 1 "cannot create a temporary directory"
"do_$command"
