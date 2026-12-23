# Converts Valve KeyValues text files (VDF, ACF) to JSON, one line per file:
#   {"file":"...","data":{...}}  or  {"file":"...","error":"..."}
# Keys are lower-cased, since Steam does not keep their case stable.
#
# usage: LC_ALL=C awk -f vdf2json.awk -- FILE...
# (the C locale lets bytes, such as UTF-8 titles, pass through unchanged)

BEGIN {
    for (i = 1; i < 32; i++)
        control[sprintf("%c", i)] = sprintf("\\u%04x", i)
    for (n = 1; n < ARGC; n++)
        convert(ARGV[n])
    exit
}

function quote(s,    out, i, c, len) {
    if (s !~ /["\\\001-\037]/)
        return "\"" s "\""
    len = length(s)
    for (i = 1; i <= len; i++) {
        c = substr(s, i, 1)
        if (c == "\"" || c == "\\")
            out = out "\\" c
        else if (c in control)
            out = out control[c]
        else
            out = out c
    }
    return "\"" out "\""
}

function member(json) {
    if (members[depth]++)
        out = out ","
    out = out json
}

# A string is a key, or the value of the pending key.
function token(s) {
    if (pending) {
        member(quote(key) ":" quote(s))
        pending = 0
    } else {
        key = tolower(s)
        pending = 1
    }
}

function brace(c) {
    if (c == "{") {
        if (!pending) {
            error = "unexpected {"
            return
        }
        member(quote(key) ":{")
        pending = 0
        members[++depth] = 0
    } else if (pending || !depth) {
        error = "unexpected }"
    } else {
        out = out "}"
        depth--
    }
}

function parse(line,    i, len, c) {
    len = length(line)
    for (i = 1; i <= len && error == ""; i++) {
        c = substr(line, i, 1)
        if (in_string) {
            if (c == "\"") {
                in_string = 0
                token(buffer)
            } else if (c == "\\" && i < len) {
                c = substr(line, ++i, 1)
                if (c == "n")
                    buffer = buffer "\n"
                else if (c == "t")
                    buffer = buffer "\t"
                else if (c == "\\" || c == "\"")
                    buffer = buffer c
                else
                    buffer = buffer "\\" c
            } else {
                buffer = buffer c
            }
        } else if (c == "\"") {
            in_string = 1
            buffer = ""
        } else if (c == "{" || c == "}") {
            brace(c)
        } else if (c == "/" && substr(line, i + 1, 1) == "/") {
            break
        } else if (c == "[") {
            # A platform condition, such as [$WIN32].
            while (i < len && substr(line, i, 1) != "]")
                i++
        } else if (c != " " && c != "\t") {
            error = "unexpected character"
        }
    }
    if (in_string)
        buffer = buffer "\n"
}

function convert(file,    line, status, part, number) {
    depth = pending = in_string = 0
    members[0] = 0
    buffer = error = ""
    out = "{"
    while (error == "" && (status = (getline line < file)) > 0) {
        if (!number++)
            sub(/^\357\273\277/, "", line)
        gsub(/\000/, "", line)
        sub(/\r$/, "", line)
        # Shortcut for the usual line, "key" "value" without escapes.
        if (!in_string && line !~ /\\/ && line ~ /^[ \t]*"[^"]*"[ \t]*"[^"]*"[ \t]*$/) {
            split(line, part, "\"")
            token(part[2])
            token(part[4])
        } else {
            parse(line)
        }
    }
    close(file)
    if (error == "") {
        if (status < 0)
            error = "cannot read"
        else if (in_string || depth || pending)
            error = "truncated"
        else if (!members[0])
            error = "no data"
    }
    if (error == "")
        printf "{\"file\":%s,\"data\":%s}}\n", quote(file), out
    else
        printf "{\"file\":%s,\"error\":%s}\n", quote(file), quote(error)
}
