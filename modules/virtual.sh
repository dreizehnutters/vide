# ---= virtual host header brute force (JSON + merged JSONL) =---
# shellcheck disable=SC2034
printf "${OP}${IN}%s host header brute force:${RST}\n" "$(basename "${BASH_SOURCE[0]}")"

if ! require_bin "$FFUF" "ffuf"; then
    return 0
fi
if [[ ! -f "$VWORDLIST" ]]; then
    printf "${EP}virtual host wordlist not found: '%s' (skipping virtual)\n" "$VWORDLIST" >&2
    return 0
fi

mkdir -p "$VIRTUAL_DIR"

# Deduplicate targets to unique scheme://host[:port] base URLs
vhost_bases="${TMP_DIR}/vhost_bases.txt"
: >"$vhost_bases"
while IFS= read -r TARGET; do
    [[ -z "$TARGET" || "$TARGET" == \#* ]] && continue
    parse "$TARGET"
    printf '%s\n' "$BASE_URL" >>"$vhost_bases"
    unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL
done < <(grep -v '^[[:space:]]*#' "$TARGETS_FILE" | sed '/^[[:space:]]*$/d')
sort -u -V -o "$vhost_bases" "$vhost_bases"

NUM_WS="$(count_lines "$vhost_bases")"
while IFS= read -r TARGET; do
    [[ -z "$TARGET" ]] && continue
    [[ "$SKIP_MODULE" == "true" ]] && break

    parse "$TARGET"
    l2 "vhost fuzz"
    host_slug="$(sanitize_filename "${PROTO}_${IP}_${PORT}")"
    vhost_suffix="${VHOST_DOMAIN:-$(strip_brackets "$IP")}"
    if [[ -z "${VHOST_DOMAIN:-}" ]] && is_ip_literal "$IP"; then
        printf "\t${QP}vhost fuzzing bare IP '%s' without --vhost-domain (pass --vhost-domain <domain> for real vhost discovery)\n" "$IP" >&2
    fi

    if [[ "${FFUF_OUTFORMAT}" == "all" ]]; then
        vhost_out="${VIRTUAL_DIR}/${host_slug}"
    else
        vhost_out="${VIRTUAL_DIR}/${host_slug}.${FFUF_OUTFORMAT}"
    fi

    vhost_cmd=(
        "$FFUF" -u "$BASE_URL"
        -H "Host: FUZZ.${vhost_suffix}"
        -w "$VWORDLIST"
        -ac -mc all -c
        -t "$THREADS"
        -of "$FFUF_OUTFORMAT"
        -o "$vhost_out"
    )
    [[ -n "${CUSTOM_HEADER:-}" ]] && vhost_cmd+=(-H "$CUSTOM_HEADER")
    [[ -n "${PROXY:-}" ]] && vhost_cmd+=(-x "$PROXY")

    run_cmd "${vhost_cmd[@]}" </dev/null || true

    ((COUNTER++))
    unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL host_slug vhost_suffix vhost_out vhost_cmd
done <"$vhost_bases"

if [[ "${DRY_RUN:-false}" != "true" && ( "${FFUF_OUTFORMAT}" == "json" || "${FFUF_OUTFORMAT}" == "all" ) ]]; then
    : >"${VIRTUAL_DIR}/all.jsonl"
    : >"${VIRTUAL_DIR}/hits.txt"
    while IFS= read -r -d '' jf; do
        append_json_to_jsonl "$jf" "${VIRTUAL_DIR}/all.jsonl" '.results[]?'
    done < <(find "$VIRTUAL_DIR" -maxdepth 1 -type f -name '*.json' -print0)
    if [[ -s "${VIRTUAL_DIR}/all.jsonl" && -n "${JQ:-}" && -x "$JQ" ]]; then
        # shellcheck disable=SC2016
        "$JQ" -r '[(.status // "-" | tostring), (.length // "-" | tostring), (.host // ""), (.url // ""), (if (.redirectlocation // "") != "" then "-> " + .redirectlocation else empty end)] | join("\t")' \
            "${VIRTUAL_DIR}/all.jsonl" | sort -u >"${VIRTUAL_DIR}/hits.txt" 2>/dev/null || true
    fi
    if [[ "${FFUF_HTML:-false}" == "true" ]]; then
        write_ffuf_html_report "${VIRTUAL_DIR}/all.jsonl" "${VIRTUAL_DIR}/report.html" "vide.sh - Virtual Host Fuzzing Report" "true"
    fi
fi

unset vhost_bases
# epilog
COUNTER=1
