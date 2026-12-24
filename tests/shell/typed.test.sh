#!/usr/bin/env bash
# What is typed on the settings page (ui/Typed.js): a command line split into
# arguments and written so that it splits back into the same ones, and the path
# of a picture. Run by qs itself, without a display. Exit code 77: skipped.
set -euo pipefail

self=$(readlink -f -- "${BASH_SOURCE[0]}")
root=$(dirname -- "$(dirname -- "$(dirname -- "$self")")")
command -v qs >/dev/null || {
    echo "skipped: qs not found"
    exit 77
}

work=$(mktemp -d)
trap 'rm -rf -- "${work:?}"' EXIT
mkdir -m 700 "$work/run"

cat >"$work/shell.qml" <<QML
import QtQuick
import Quickshell
import "file://$root/shell/ui/Typed.js" as Typed
QML
cat >>"$work/shell.qml" <<'QML'

ShellRoot {
    property int failures: 0
    property int checks: 0

    function same(what: string, got: var, want: var): void {
        checks++;
        if (JSON.stringify(got) === JSON.stringify(want)) return;
        failures++;
        console.info("typed: FAILED " + what + ": " + JSON.stringify(got) + ", not " + JSON.stringify(want));
    }

    Component.onCompleted: {
        const home = "/home/someone";
        const split = line => Typed.split(line, home);
        const args = (line, want) => same("split " + JSON.stringify(line), split(line), { args: want });
        const refused = line => same("refused " + JSON.stringify(line), split(line).error !== undefined, true);

        args("", []);
        args("  \t\n ", []);
        args("game", ["game"]);
        args("  steam  -applaunch\t620\n", ["steam", "-applaunch", "620"]);
        args("'a b' \"c d\" e\\ f", ["a b", "c d", "e f"]);
        args("a'b c'd\"e f\"g", ["ab cde fg"]);
        args("x '' \"\" y", ["x", "", "", "y"]);
        args("'it''s' \"it's\"", ["its", "it's"]);
        args("\"a \\\"b\\\" \\\\ \\n\"", ["a \"b\" \\ \\n"]);
        args("'a \\ \"b\"'", ["a \\ \"b\""]);
        args("\\'a\\\" \\\\", ["'a\"", "\\"]);
        args("$HOME * | > ; & `x` $(y)", ["$HOME", "*", "|", ">", ";", "&", "`x`", "$(y)"]);
        args("~/bin/game --save=~/x ~/", [home + "/bin/game", "--save=~/x", home + "/"]);
        args("~ ~user/x '~/x' \"~/x\" \\~/x ''~/x", ["~", "~user/x", "~/x", "~/x", "~/x", "~/x"]);
        args("~/\"My Games\"/run", [home + "/My Games/run"]);
        refused("a 'b");
        refused("a \"b");
        refused("a \"b\\\"");
        refused("a b\\");

        // Whatever the arguments, the line shown for them gives them back.
        const odd = ["", " ", "a", "a b", "'", "\"", "''", "\"'", "it's \"so\"", "\\", "a\\b", "\\\\'",
            "~", "~/", "~/x", "a~/b", "$x", "*", "-n", "--", "é ü 漢字 🎮", "line\nbreak", "cr\r\nlf",
            "tab\there", "a\u00a0b", "a\u2028b", "trailing\\", "'quoted'", "\"quoted\"", " lead", "trail "];
        for (const one of odd)
            same("round trip of " + JSON.stringify(one), split(Typed.quote(["run", one, "end"])),
                { args: ["run", one, "end"] });
        same("round trip of all", split(Typed.quote(odd)), { args: odd });
        for (let i = 0; i < odd.length; i++)
            for (let j = 0; j < odd.length; j++) {
                const made = [odd[i] + odd[j], odd[j]];
                if (JSON.stringify(split(Typed.quote(made))) !== JSON.stringify({ args: made }))
                    same("round trip of " + JSON.stringify(made), split(Typed.quote(made)), { args: made });
            }
        same("plain words stay bare", Typed.quote(["gio", "launch", "/usr/share/applications/a.desktop"]),
            "gio launch /usr/share/applications/a.desktop");
        same("quoted", Typed.quote(["a b", "", "it's"]), "'a b' '' \"it's\"");

        const picture = (text, path) => same("picture " + JSON.stringify(text), Typed.picture(text, home),
            { path: path });
        const noPicture = text => same("no picture " + JSON.stringify(text),
            Typed.picture(text, home).error !== undefined, true);
        picture("", "");
        picture("  \n", "");
        picture("/a/b c.png", "/a/b c.png");
        picture("  /a/b.png \n", "/a/b.png");
        picture("/a/50%.png", "/a/50%.png");
        picture("~/b.png", home + "/b.png");
        picture("file:///a/b%20c%C3%A9%23.png", "/a/b cé#.png");
        picture("file://localhost/a/b.png", "/a/b.png");
        picture("file:///a/one.png\r\nfile:///a/two.png\r\n", "/a/one.png");
        picture("/a/one.png\n/a/two.png", "/a/one.png");
        noPicture("b.png");
        noPicture("./b.png");
        noPicture("file://elsewhere/a.png");
        noPicture("file:a.png");
        noPicture("file:///a/%zz.png");
        noPicture("https://example.com/a.png");

        console.info("typed: " + checks + " checks, " + failures + " failed");
    }

    // Not at once, before anything listens for it.
    Timer {
        interval: 50
        running: true
        onTriggered: Qt.quit()
    }
}
QML

status=0
output=$(env -u WAYLAND_DISPLAY -u DISPLAY NO_COLOR=1 XDG_RUNTIME_DIR="$work/run" XDG_CACHE_HOME="$work/cache" \
    QT_QPA_PLATFORM=offscreen timeout 30 qs --path "$work" 2>&1) || status=$?
grep -F "typed: " <<<"$output" || {
    printf '%s\n' "$output"
    exit 1
}
grep -qE "typed: [1-9][0-9]+ checks, 0 failed" <<<"$output" || {
    printf '%s\n' "$output"
    exit 1
}
((status == 0)) || { echo "qs: exit status $status"; printf "%s\n" "$output"; exit 1; }
