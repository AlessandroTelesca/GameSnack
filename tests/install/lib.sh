# Sourced by the install tests: a throwaway HOME, a copy of the checkout in it,
# and a PATH with only links to harmless tools and fakes, so that the real
# systemctl and meson cannot be reached.

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
tmp=$(mktemp -d)
tmp=$(cd -- "$tmp" && pwd -P)
trap 'rm -rf -- "${tmp:?}"' EXIT
fails=0

export HOME=$tmp/home XDG_CONFIG_HOME=$tmp/home/.config XDG_DATA_HOME=$tmp/home/.local/share
export XDG_CACHE_HOME=$tmp/home/.cache XDG_RUNTIME_DIR=$tmp/runtime
export LOG=$tmp/calls
unset CC WAYLAND_DISPLAY NIRI_SOCKET DBUS_SESSION_BUS_ADDRESS GAMESNACK_INSTALL_UID
# Nor which compositor this runs under, unless a test says one.
unset XDG_CURRENT_DESKTOP MANGO_INSTANCE_SIGNATURE GAMESNACK_COMPOSITOR
mkdir -p "$HOME" "$XDG_RUNTIME_DIR" "$tmp/bin"
: >"$LOG"

for tool in bash env dirname readlink mkdir mktemp mv rm ln chmod cat flock sleep awk jq find timeout setpriv cmp sha256sum od realpath; do
    real=$(command -v "$tool") || { echo "$tool not found"; exit 77; }
    ln -s "$real" "$tmp/bin/$tool"
done

# fake NAME [BODY]: records "NAME ARGS" in $LOG, then runs BODY.
fake() {
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s $*" >>"$LOG"\n%s\n' "$1" "${2-}" >"$tmp/bin/$1"
    chmod +x "$tmp/bin/$1"
}
for tool in systemctl meson ninja cc qs niri sqlite3 curl; do
    fake "$tool"
done

# checkout DIR: a copy of what install.sh needs.
checkout() {
    mkdir -p -- "$1"
    cp -R -- "$repo/install.sh" "$repo/bin" "$repo/backend" "$repo/systemd" "$repo/native" "$1/"
}

co=$tmp/checkout
checkout "$co"
unit=$XDG_CONFIG_HOME/systemd/user/gamesnack.service
link=$HOME/.local/bin/gamesnack

# install [ARGS...]: of the checkout $co; sets status, out (both streams).
installer() {
    status=0
    out=$(PATH=$tmp/bin bash "$co/install.sh" "$@" 2>&1) || status=$?
}

check() {
    local what=$1
    shift
    "$@" && return
    printf 'FAILED: %s\n  status %s\n%s\n' "$what" "${status-}" "${out-}"
    fails=1
}

has() { [[ $out == *"$1"* ]]; }
logged() { grep -qxF -- "$1" "$LOG"; }
absent() { [[ ! -e $1 && ! -L $1 ]]; }

# Every file, link and content below HOME.
snapshot() {
    command find "$HOME" -printf '%p %y %l %m\n' | sort
    command find "$HOME" -type f -exec sha256sum {} + | sort
}
