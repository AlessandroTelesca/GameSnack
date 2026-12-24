import QtQuick
import Quickshell
import Quickshell.Io

// Starts games through niri, so that they are children of niri: as children of
// GameSnack they would end with it.
Scope {
    id: root

    // The game on its way: from the activation until a window opens, the start
    // fails or "wait" has passed. "" if none.
    property string launchingId: ""

    // niri has taken the command.
    signal accepted(id: string)
    // The game was not started. "reason" is for the user.
    signal failed(id: string, reason: string)

    // How long a start counts as on its way. The variable is for the tests.
    readonly property int wait: Number(Quickshell.env("GAMESNACK_LAUNCH_WAIT_MS")) || 15000
    // id -> when it was started. These are not started a second time yet.
    property var starts: new Map()

    // Run by bash with the launch command as its arguments, which are never read
    // as code: looks for the program, then hands the command to niri. niri
    // starts it, and niri's PATH and working directory may differ from ours, so
    // a child of niri is asked before a program is called missing. In doubt it
    // is started. Exit status: 96 not installed, 97 not a program, else niri's.
    readonly property string script: `
        p=$1
        case $p in
            /*) f=$p ;;
            "~/"*) f=$HOME/\${p#??} ;;  # niri expands this
            *) f= ;;
        esac
        if [[ $f ]]; then
            [[ -e $f ]] || exit 96
            [[ -f $f && -x $f ]] || exit 97
        else
            f=$(type -P -- "$p")
            if [[ $p == */* || $f != /* || ! -f $f || ! -x $f ]] &&
                answer=$(mktemp "\${XDG_RUNTIME_DIR:-/tmp}/gamesnack-found.XXXXXX"); then
                if timeout 2 niri msg action spawn -- /bin/sh -c 'command -v -- "$1" >/dev/null; echo $? >"$2"' \
                    sh "$p" "$answer" >/dev/null 2>&1; then
                    for ((i = 0; i < 50; i++)); do
                        [[ -s $answer ]] && break
                        sleep 0.02
                    done
                fi
                read -r found <"$answer"
                rm -f -- "$answer"
                # No answer is not a "no".
                [[ $found != [1-9]* ]] || exit 96
            fi
        fi
        exec niri msg action spawn -- "$@"`

    // Ids, titles and program names come from a file.
    function printable(text: string): string {
        return text.replace(/[\x00-\x1f\x7f-\x9f\u2028\u2029]/g, " ");
    }

    // False if the entry has no command: then nothing at all happens. The
    // arguments are untrusted: they go to niri as they are, never through a shell.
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
        const call = spawn.createObject(root, {
            gameId: game.id,
            // The name alone: the message needs no path.
            program: printable(game.launch[0].replace(/\/+$/, "").split("/").pop() || game.launch[0]),
            // Through env, so that a missing bash is just another failed command.
            command: ["env", "bash", "-c", script, "gamesnack-launch", ...game.launch]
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

    function finished(id: string, problem: string, reason: string): void {
        if (problem === "") {
            console.info("gamesnack: launch " + printable(id));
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

    // One per start, so that a niri that hangs does not hold up the next one.
    // Must stay short-lived: children inherit the lock that "gamesnack run" holds.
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

            stderr: StdioCollector { id: errors }
            onExited: (exitCode, exitStatus) => status = exitStatus === 0 ? exitCode : -1
            // Not "exited", which is not sent when the start itself fails.
            onRunningChanged: {
                if (running) return;
                let problem = "";
                let reason = "niri did not answer";
                if (hung) problem = reason;
                else if (status === 96) problem = reason = program + " is not installed";
                else if (status === 97) problem = reason = program + " cannot be run";
                else if (status === 127) problem = "niri not found";
                else if (status !== 0) problem = "niri msg failed: " + (errors.text.trim().split("\n")[0] || "no message");
                root.finished(gameId, problem, reason);
                destroy();
            }
        }
    }
}
