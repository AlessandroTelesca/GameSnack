#!/usr/bin/env bash
# The key: on no command line, in no output and in no file, and sent to the API
# alone. The last part runs the real curl against a local server.
set -euo pipefail
source "${BASH_SOURCE[0]%/*}/lib.sh"

settings_key
library "$(game steam:1 One)" "$(game manual:two Two)"
search "2|Two"

: >"$tmp/output"
# collect COMMAND...
collect() {
    run "$@"
    printf '%s\n%s\n' "$out" "$err" >>"$tmp/output"
}
collect "$artwork" fetch
eq "fetch" 0 "$status"
rm -rf -- "${store:?}"
collect bash -x "$artwork" fetch
eq "traced" 0 "$status"
rm -rf -- "${store:?}"
for failure in 'code=401; json ""' 'code=429; retry=999; json ""' 'status=28'; do
    route "$failure"
    collect bash -x "$artwork" fetch
    if [[ -f $index ]]; then
        jq '.notBefore = 0' "$index" >"$tmp/index"
        cp "$tmp/index" "$index"
    fi
done
unroute
collect "$artwork" fetch
collect "$artwork" apply

eq "sent through stdin" "header = \"Authorization: Bearer $key\"" "$(grep -m1 . "$FAKE/stdin")"
[[ $(<"$FAKE/argv") != *"$key"* ]] || fail "the key is on a command line"
[[ $(<"$tmp/output") != *"$key"* ]] || fail "the key is in the output"
found=$(grep -rlF "$key" "$tmp" | while read -r path; do echo "${path#"$tmp"/}"; done | sort | paste -sd' ')
eq "files with the key" "config/gamesnack/settings.json fake/stdin" "$found"

eq "API with the key" "" "$(requests | grep ' https://www\.steamgriddb\.com/api/' | grep -v '^auth ' || true)"
eq "others without" "" "$(requests | grep -v ' https://www\.steamgriddb\.com/api/' | grep -v '^plain ' || true)"
# Every call: no configuration file, https only, no following of redirects.
while IFS= read -r line; do
    [[ $line == "-q "* && $line == *"--proto =https "* && $line == *"--user-agent gamesnack "* &&
        $line == *"--max-filesize "* && $line == *"--connect-timeout "* && $line == *"--max-time "* &&
        " $line " != *" -L "* && $line != *--location* && $line != *--insecure* && $line != *" -k "* ]] ||
        fail "curl was called as: $line"
done <"$FAKE/argv"

# The real curl accepts all that and sends what is meant.
if ! command -v openssl >/dev/null || [[ ! -x /usr/bin/curl ]]; then
    finish
fi
openssl req -x509 -newkey rsa:2048 -nodes -subj /CN=localhost -days 1 \
    -keyout "$tmp/tls.key" -out "$tmp/tls.crt" 2>/dev/null
server=""
for _ in 1 2 3 4 5; do
    port=$((20000 + RANDOM % 20000))
    {
        # Answer once the request has arrived, so that it is read.
        for ((i = 0; i < 100; i++)); do
            ! grep -q '^User-Agent' "$tmp/received" 2>/dev/null || break
            sleep 0.1
        done
        printf 'HTTP/1.1 429 Too Many Requests\r\nRetry-After: 777\r\nContent-Length: 0\r\nConnection: close\r\n\r\n'
    } |
        timeout 20 openssl s_server -accept "127.0.0.1:$port" -naccept 1 -cert "$tmp/tls.crt" \
            -key "$tmp/tls.key" -quiet >"$tmp/received" 2>"$tmp/server.err" &
    server=$!
    sleep 0.5
    kill -0 "$server" 2>/dev/null && break
done
# Only the address is changed, and the certificate accepted.
cat >"$tmp/bin/curl" <<EOC
#!/usr/bin/env bash
args=()
while ((\$#)); do
    if [[ \$1 == --url ]]; then
        args+=(--url "https://127.0.0.1:$port/\${2#https://*/}")
        shift 2
    else
        args+=("\$1")
        shift
    fi
done
exec /usr/bin/curl "\${args[@]}" --insecure --noproxy '*'
EOC
# Would be read without -q, and would write the headers to a file.
printf 'trace-ascii = "%s"\n' "$tmp/trace" >"$HOME/.curlrc"
library "$(game steam:1 One)"
rm -rf -- "${store:?}"
fetch
eq "real curl" 69 "$status"
has "real curl: Retry-After was read" "$out" "stopped: SteamGridDB asked to wait"
eq "real curl: pause" true "$(jq --argjson now "$EPOCHSECONDS" '.notBefore - $now | . > 700 and . <= 777' "$index")"
# It writes what it got when it ends.
wait "$server" || true
received=$(tr -d '\r' <"$tmp/received")
has "real curl: key" "$received" "Authorization: Bearer $key"
has "real curl: user agent" "$received" "User-Agent: gamesnack"
has "real curl: request" "$received" "GET /api/v2/grids/steam/1?dimensions=600x900&"
[[ ! -e $tmp/trace ]] || fail "~/.curlrc was read"
wait || true

finish
