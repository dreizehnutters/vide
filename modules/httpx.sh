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

# If XML PTR hostnames failed local DNS resolution, automatically fall back to their XML IP addresses
if [[ "${DRY_RUN:-false}" != "true" && -s "$HTTPX_JSONL" && -s "${HOST_IP_MAP_FILE:-}" && -n "${JQ:-}" && -x "$JQ" ]]; then
    httpx_fb_targets="${TMP_DIR}/httpx_ip_fallback.txt"
    httpx_fb_jsonl="${TMP_DIR}/httpx_ip_fallback.jsonl"
    : >"$httpx_fb_targets"

    while IFS= read -r failed_input; do
        [[ -z "$failed_input" ]] && continue
        parse "$failed_input"
        mapped_ip="$(lookup_host_ip "$(strip_brackets "$IP")")"
        if [[ -n "$mapped_ip" ]]; then
            if [[ "$PORT" -gt 0 ]]; then
                format_host_port "$mapped_ip" "$PORT" >>"$httpx_fb_targets"
                printf '\n' >>"$httpx_fb_targets"
            else
                printf '%s\n' "$mapped_ip" >>"$httpx_fb_targets"
            fi
        fi
        unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL mapped_ip
    done < <("$JQ" -r 'select((.failed // false) == true and ((.error // "") | test("no address found for host|no such host"; "i"))) | .input // empty' "$HTTPX_JSONL" 2>/dev/null | sort -u)

    sort -u -V -o "$httpx_fb_targets" "$httpx_fb_targets"
    if [[ -s "$httpx_fb_targets" ]]; then
        fb_count="$(count_lines "$httpx_fb_targets")"
        printf "\t${EP}DNS lookup failed for XML PTR hostname(s); retrying %s target(s) via IP address\n" "$fb_count" >&2
        fb_cmd=(
            "$HTTPX" -l "$httpx_fb_targets" -nf -nc -json
            -H "User-Agent: ${SCAN_HEADER}"
            -ldp -nfs -server -probe -title -sc -cl -td -websocket
            -stats -threads "$THREADS" -rate-limit "$RATE_LIMIT"
            -o "$httpx_fb_jsonl"
        )
        [[ -n "${HTTPX_METHODS:-}" ]] && fb_cmd+=(-x "$HTTPX_METHODS")
        [[ -n "${CUSTOM_HEADER:-}" ]] && fb_cmd+=(-H "$CUSTOM_HEADER")
        [[ -n "${PROXY:-}" ]] && fb_cmd+=(-http-proxy "$PROXY")
        run_cmd "${fb_cmd[@]}" || true
        [[ -s "$httpx_fb_jsonl" ]] && cat "$httpx_fb_jsonl" >>"$HTTPX_JSONL"
        unset fb_cmd fb_count
    fi
    unset httpx_fb_targets httpx_fb_jsonl failed_input
fi

: >"$WS_FILE"
: >"$HTTPS_SERVERS"
: >"$HTTP_SERVERS"
: >"$HTTPX_LOG"

if [[ -s "$HTTPX_JSONL" ]]; then
    if [[ -n "${JQ:-}" && -x "$JQ" ]]; then
        # Exclude plain HTTP 400 responses on ports where HTTPS is already live (e.g. nginx 400 on :443/:8443)
        # shellcheck disable=SC2016
        "$JQ" -rs '
            (map(select((.failed // false) == false and ((.url // "") | startswith("https://"))) | .url | sub("^https://"; "")) | unique) as $https_auths
            | .[]
            | select((.failed // false) == false)
            | select((.url // "") | test("^https?://"))
            | select(
                ((.url | startswith("http://"))
                 and ((.status_code // 0) == 400)
                 and ((.url | sub("^http://"; "")) as $a | ($https_auths | index($a)) != null)) | not
            )
            | .url
        ' "$HTTPX_JSONL" | sort -u -V >"$WS_FILE" || true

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
