# ---= scan for web servers among all found ips/ports =---
# shellcheck disable=SC2034
printf "${OP}${IN}%s probing:${RST}\n" "$(basename "${BASH_SOURCE[0]}")"

if ! require_bin "$HTTPX" "httpx"; then
    cp "$RAW_TARGETS_FILE" "$WS_FILE"
    WEB_TARGETS_FILE="$WS_FILE"
    TARGETS_FILE="$WEB_TARGETS_FILE"
    return 0
fi

mkdir -p "$HTTPX_DIR"

httpx_cmd=(
    "$HTTPX" -l "$RAW_TARGETS_FILE" -nf -nc -json
    -H "User-Agent: ${SCAN_HEADER}"
    -ldp -nfs -server -probe -title -sc -cl -td -websocket
    -stats -threads "$THREADS" -rate-limit "$RATE_LIMIT"
    -o "$HTTPX_JSONL"
)
[[ -n "${HTTPX_METHODS:-}" ]] && httpx_cmd+=(-x "$HTTPX_METHODS")
[[ -n "${CUSTOM_HEADER:-}" ]] && httpx_cmd+=(-H "$CUSTOM_HEADER")
[[ -n "${PROXY:-}" ]] && httpx_cmd+=(-http-proxy "$PROXY")

run_cmd "${httpx_cmd[@]}" || true
unset httpx_cmd

: >"$WS_FILE"
: >"$HTTPS_SERVERS"
: >"$HTTP_SERVERS"
: >"$HTTPX_LOG"

if [[ -s "$HTTPX_JSONL" ]]; then
    if [[ -n "${JQ:-}" && -x "$JQ" ]]; then
        "$JQ" -r 'select((.failed // false) == false) | .url // empty' "$HTTPX_JSONL" \
            | grep -E '^https?://' \
            | sort -u -V >"$WS_FILE" || true

        # Generate concise human-readable summary alongside scan.jsonl
        "$JQ" -r 'select((.failed // false) == false) | [
            (.url // ""),
            ("[" + ((.status_code // "-") | tostring) + "]"),
            ("[" + (.title // "") + "]"),
            ("[" + ((.tech // []) | join(",")) + "]")
        ] | join(" ")' "$HTTPX_JSONL" >"$HTTPX_LOG" 2>/dev/null || true
    else
        sed -r 's/\x1B\[[0-9;]*[mK]//g' "$HTTPX_JSONL" \
            | awk '!/\[FAILED\]/ && $1 ~ /^https?:\/\// {print $1}' \
            | sort -u -V >"$WS_FILE" || true
        cp "$HTTPX_JSONL" "$HTTPX_LOG"
    fi

    grep '^https://' "$WS_FILE" >"$HTTPS_SERVERS" || true
    grep '^http://' "$WS_FILE" >"$HTTP_SERVERS" || true
fi

WEB_TARGETS_FILE="$WS_FILE"

if [[ -n "${HTTP_ONLY:-}" ]]; then
    WEB_TARGETS_FILE="$HTTP_SERVERS"
elif [[ -n "${HTTPS_ONLY:-}" ]]; then
    WEB_TARGETS_FILE="$HTTPS_SERVERS"
fi

TARGETS_FILE="$WEB_TARGETS_FILE"
