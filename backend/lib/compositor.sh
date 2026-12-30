# shellcheck shell=bash
# Which compositor this runs under. The same rule as shell/compositor/Choice.js,
# which explains it; tests/compositor/choice.test.sh holds the two together.

# compositor: prints "niri", "mango", "hyprland", "other" or what
# GAMESNACK_COMPOSITOR says.
compositor() {
    local name=${GAMESNACK_COMPOSITOR-} socket=${NIRI_SOCKET-} display=${WAYLAND_DISPLAY-}
    local theirs="" entry desktops=()
    if [[ -n $name ]]; then
        printf '%s' "$name"
        return
    fi
    # niri names it niri.<display>.<pid>.sock.
    [[ ! ${socket##*/} =~ ^niri\.(.+)\.[0-9]+\.sock$ ]] || theirs=${BASH_REMATCH[1]}
    display=${display##*/}
    if [[ -n $theirs && $theirs == "$display" ]]; then
        printf niri
        return
    fi
    IFS=: read -ra desktops <<<"${XDG_CURRENT_DESKTOP-}"
    for entry in "${desktops[@]}"; do
        case ${entry,,} in
            niri | mango | hyprland)
                printf '%s' "${entry,,}"
                return
                ;;
        esac
    done
    if [[ -n ${MANGO_INSTANCE_SIGNATURE-} ]]; then
        printf mango
    elif [[ -n ${HYPRLAND_INSTANCE_SIGNATURE-} ]]; then
        printf hyprland
    elif [[ -n $socket && (-z $theirs || -z $display) ]]; then
        printf niri
    else
        printf other
    fi
}
