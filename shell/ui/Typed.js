.pragma library

// What is typed into the settings page, as what it means. No shell is involved
// anywhere: a command is split here into the arguments it is started with.

const space = /[ \t\n\r]/;

// {args} of a command line, or {error}. Spaces part the arguments; single and
// double quotes and the backslash work as in a shell, and nothing else does. An
// argument which begins with ~/, unquoted, begins in "home".
function split(line, home) {
    const args = [];
    let word = null, tilde = false;
    const end = () => {
        if (word !== null) args.push(tilde && home ? home.replace(/\/+$/, "") + word.slice(1) : word);
        word = null;
        tilde = false;
    };
    for (let i = 0; i < line.length; i++) {
        const c = line[i];
        if (space.test(c)) {
            end();
            continue;
        }
        if (word === null) {
            word = "";
            tilde = c === "~" && line[i + 1] === "/";
        }
        if (c === "'") {
            const close = line.indexOf("'", i + 1);
            if (close < 0) return { error: "A quote ' is not closed." };
            word += line.slice(i + 1, close);
            i = close;
        } else if (c === '"') {
            for (i++; i < line.length && line[i] !== '"'; i++) {
                if (line[i] === "\\" && (line[i + 1] === "\\" || line[i + 1] === '"')) i++;
                word += line[i];
            }
            if (i >= line.length) return { error: "A quote \" is not closed." };
        } else if (c === "\\") {
            if (i + 1 >= line.length) return { error: "Nothing follows the \\ at the end." };
            word += line[++i];
        } else {
            word += c;
        }
    }
    end();
    return { args: args };
}

// A line which split() turns back into exactly these arguments.
function quote(args) {
    return args.map(arg => {
        if (arg !== "" && !space.test(arg) && !/['"\\]/.test(arg) && !arg.startsWith("~/")) return arg;
        if (!arg.includes("'")) return "'" + arg + "'";
        return '"' + arg.replace(/[\\"]/g, "\\$&") + '"';
    }).join(" ");
}

// {path} of what was typed or pasted for a picture, "" for none, or {error}.
// The first line counts; a file:// URI is taken apart.
function picture(text, home) {
    let path = text.trim().split(/[\n\r]/)[0].trim();
    if (path === "") return { path: "" };
    if (/^file:/i.test(path)) {
        const found = path.match(/^file:\/\/(localhost)?(\/.*)$/i);
        if (found === null) return { error: "That is not the address of a file on this computer." };
        try {
            path = decodeURIComponent(found[2]);
        } catch (error) {
            return { error: "That address of a file is broken." };
        }
    } else if (path.startsWith("~/") && home) {
        path = home.replace(/\/+$/, "") + path.slice(1);
    }
    if (!path.startsWith("/")) return { error: "Give the full path of the file, starting with / or ~/." };
    return { path: path };
}
