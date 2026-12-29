import QtQuick
import Quickshell
import Quickshell.Io

// Starts games through the user's systemd, each in a unit of its own: as
// children of GameSnack, or in its service, they would end with it.
Scope {
    id: root

    // The game on its way: from the activation until a window opens, the start
    // fails or "wait" has passed. "" if none.
    property string launchingId: ""

    // The game has been started.
    signal accepted(id: string)
    // The game was not started. "reason" is for the user.
    signal failed(id: string, reason: string)

    // How long a start counts as on its way. The variable is for the tests.
    readonly property int wait: Number(Quickshell.env("GAMESNACK_LAUNCH_WAIT_MS")) || 15000
    // id -> when it was started. These are not started a second time yet.
    property var starts: new Map()

    // Run by bash with the start of a unit name, a description and the launch
    // command as its arguments; the command is never read as code. Looks for the
    // program as the game will (same PATH, from $HOME) and has systemd run it.
    // Without a user manager the game gets a session of its own. Prints the way
    // taken. Exit status: 96 not installed, 97 not a program, else of
    // systemd-run or setsid. Its variables are named gs_..., so that none of them
    // changes one which the game gets.
    readonly property string script: `
        gs_unit=$1-$EPOCHSECONDS-$$.service gs_description=$2 gs_program=$3
        shift 3

        # GameSnack's own, or of its service: not for the game. bin/gamesnack
        # keeps the user's QT_QPA_PLATFORM, if there was one.
        unset INVOCATION_ID JOURNAL_STREAM NOTIFY_SOCKET SYSTEMD_EXEC_PID "\${!MANAGERPID@}" \
            "\${!MEMORY_PRESSURE_@}" "\${!LISTEN_@}" "\${!WATCHDOG_@}" "\${!QS_@}" "\${!__QS@}" \
            QT_QPA_PLATFORM OLDPWD
        [[ -z \${GAMESNACK_USER_QPA+set} ]] || export QT_QPA_PLATFORM="$GAMESNACK_USER_QPA"
        unset GAMESNACK_USER_QPA

        case $gs_program in "~/"*) gs_program=$HOME/\${gs_program#??} ;; esac
        cd -- "$HOME" 2>/dev/null || cd /
        if [[ $gs_program == */* ]]; then
            [[ -e $gs_program ]] || exit 96
            gs_file=$gs_program
        else
            gs_file=$(type -P -- "$gs_program") || exit 96
        fi
        [[ -f $gs_file && -x $gs_file ]] || exit 97
        [[ $gs_file == /* ]] || gs_file=$PWD/$gs_file

        # Asked before anything is started: after a start which may have worked,
        # there is no second try.
        if command -v systemd-run >/dev/null &&
            timeout 2 systemctl --user show --property=Version >/dev/null 2>&1; then
            # systemd takes no value which is not UTF-8, and would start nothing.
            gs_utf8=$'^([\\x01-\\x7f]|[\\xc2-\\xdf][\\x80-\\xbf]|\\xe0[\\xa0-\\xbf][\\x80-\\xbf]|[\\xe1-\\xec\\xee\\xef][\\x80-\\xbf][\\x80-\\xbf]|\\xed[\\x80-\\x9f][\\x80-\\xbf]|\\xf0[\\x90-\\xbf][\\x80-\\xbf][\\x80-\\xbf]|[\\xf1-\\xf3][\\x80-\\xbf][\\x80-\\xbf][\\x80-\\xbf]|\\xf4[\\x80-\\x8f][\\x80-\\xbf][\\x80-\\xbf])*$'
            is_utf8() { local LC_ALL=C; [[ $1 =~ $gs_utf8 ]]; }
            # Names only, so that no value shows on a command line.
            gs_options=()
            for gs_name in $(compgen -e); do
                [[ $gs_name == _ ]] || ! is_utf8 "\${!gs_name}" || gs_options+=("--setenv=$gs_name")
            done
            # The user manager may have those of another session.
            for gs_name in DISPLAY XAUTHORITY NIRI_SOCKET MANGO_INSTANCE_SIGNATURE; do
                [[ -v $gs_name ]] || gs_options+=("--property=UnsetEnvironment=$gs_name")
            done
            echo "systemd unit $gs_unit"
            # A launcher may fork and exit: the unit lasts as long as any of its
            # processes. "exec" reports a program which cannot be executed.
            exec systemd-run --user --quiet --collect --slice=app.slice --service-type=exec \
                --property=ExitType=cgroup --property=OOMPolicy=continue --expand-environment=no \
                --unit="$gs_unit" --description="$gs_description" --working-directory="$PWD" \
                "\${gs_options[@]}" -- "$gs_file" "$@"
        fi

        echo "setsid, no systemd user manager"
        # The lock of "gamesnack run" is among the open files: a game must not
        # keep it.
        for gs_fd in /proc/self/fd/*; do
            gs_fd=\${gs_fd##*/}
            ((gs_fd < 3)) || exec {gs_fd}>&-
        done
        exec setsid --fork -- "$gs_file" "$@" </dev/null >/dev/null 2>&1`

    // Ids, titles and program names come from a file.
    function printable(text: string): string {
        return text.replace(/[\x00-\x1f\x7f-\x9f\u2028\u2029]/g, " ");
    }

    // False if the entry has no command: then nothing at all happens. The
    // arguments are untrusted: they reach the program as they are, never through
    // a shell.
    function launch(game: var): bool {
        if (game.launch.length === 0 || game.launch[0] === "") {
            console.warn("gamesnack: cannot launch " + printable(game.id) + ": no command in the library");
            return false;
        }
        const now = Date.now();
        // Less than nothing when the clock was set back.
        const since = now - starts.get(game.id);
        if (starts.has(game.id) && since >= 0 && since < wait) {
            console.info("gamesnack: already starting " + printable(game.id));
            return true;
        }
        starts.set(game.id, now);
        launchingId = game.id;
        expiry.restart();
        const unit = "app-gamesnack-" + String(game.id).replace(/[^A-Za-z0-9]+/g, "_").slice(0, 80);
        const description = "GameSnack: " + printable(String(game.title || game.id)).slice(0, 200);
        const call = spawn.createObject(root, {
            gameId: game.id,
            // The name alone: the message needs no path.
            program: printable(game.launch[0].replace(/\/+$/, "").split("/").pop() || game.launch[0]),
            // Through env, so that a missing bash is just another failed command.
            command: ["env", "bash", "-c", script, "gamesnack-launch", unit, description, ...game.launch]
        });
        call.running = true;
        return true;
    }

    // Any new window counts: the one of a game cannot be told apart.
    function windowOpened(): void {
        starts.clear();
        expiry.stop();
        launchingId = "";
    }

    function finished(id: string, problem: string, reason: string, way: string): void {
        if (problem === "") {
            console.info("gamesnack: launch " + printable(id) + " (" + way + ")");
            accepted(id);
            return;
        }
        console.warn("gamesnack: cannot launch " + printable(id) + ": " + problem);
        starts.delete(id);
        failed(id, reason);
        if (launchingId !== id) return;
        expiry.stop();
        launchingId = "";
    }

    Timer {
        id: expiry
        interval: root.wait
        onTriggered: root.launchingId = ""
    }

    // One per start, so that one that hangs does not hold up the next. Must stay
    // short-lived: it holds the lock that "gamesnack run" holds.
    Component {
        id: spawn

        Process {
            id: call

            required property string gameId
            required property string program
            property int status: -1
            property bool hung: false
            property Timer watchdog: Timer {
                interval: 3000
                running: call.running
                onTriggered: {
                    call.hung = true;
                    call.signal(9);
                }
            }

            stdout: StdioCollector { id: output }
            stderr: StdioCollector { id: errors }
            onExited: (exitCode, exitStatus) => status = exitStatus === 0 ? exitCode : -1
            // Not "exited", which is not sent when the start itself fails.
            onRunningChanged: {
                if (running) return;
                const way = output.text.trim();
                let problem = "";
                let reason = program + " could not be started";
                if (hung) {
                    reason = "starting " + program + " took too long";
                    problem = "no answer within 3 s (" + (way || "nothing started") + ")";
                } else if (status === 96) {
                    problem = reason = program + " is not installed";
                } else if (status === 97) {
                    problem = reason = program + " cannot be run";
                } else if (status !== 0) {
                    // systemd-run says nothing about a program it cannot execute:
                    // the journal of the unit does.
                    problem = (way || "the start") + " failed: " +
                        (errors.text.trim().split("\n")[0] || "exit status " + status);
                }
                root.finished(gameId, problem, reason, way);
                destroy();
            }
        }
    }
}
