# ---= directory brute force (JSON + merged JSONL) =---
printf "${OP}${IN}%s dir brute force:${RST}\n" "$(basename "${BASH_SOURCE[0]}")"

if ! require_bin "$FFUF" "ffuf"; then
    return 0
fi
if [[ ! -f "$WORDLIST" ]]; then
    printf "${EP}wordlist not found: '%s' (skipping ffuf)\n" "$WORDLIST" >&2
    return 0
fi

mkdir -p "$FFUF_DIR"
[[ -f "$METHODS" ]] || tr ',' '\n' <<<"${FFUF_METHODS:-GET}" | sed '/^[[:space:]]*$/d' >"$METHODS"

while IFS= read -r TARGET; do
    [[ -z "$TARGET" || "$TARGET" == \#* ]] && continue
    [[ "$SKIP_MODULE" == "true" ]] && break

    parse "$TARGET"
    l2 "ffuf dir scan"

    if [[ "$TARGET" == *'://'* ]]; then
        target_url="${TARGET%/}/FUZZ"
    else
        target_url="${BASE_URL%/}${URL_PATH%/}/FUZZ"
    fi

    if [[ "${FFUF_OUTFORMAT}" == "all" ]]; then
        out_file="${FFUF_DIR}/${FILE_NAME}"
    else
        out_file="${FFUF_DIR}/${FILE_NAME}.${FFUF_OUTFORMAT}"
    fi
    ffuf_cmd=(
        "$FFUF" -X METHOD -u "$target_url"
        -w "${METHODS}:METHOD,${WORDLIST}:FUZZ"
        -ac -c -e "$EXTENSIONS"
        -t "$THREADS"
        -of "$FFUF_OUTFORMAT"
        -o "$out_file"
    )
    [[ -n "${CUSTOM_HEADER:-}" ]] && ffuf_cmd+=(-H "$CUSTOM_HEADER")
    [[ -n "${PROXY:-}" ]] && ffuf_cmd+=(-x "$PROXY")

    run_cmd "${ffuf_cmd[@]}" </dev/null || true

    ((COUNTER++))
    unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL target_url out_file ffuf_cmd
done < <(grep -v '^[[:space:]]*#' "$TARGETS_FILE" | sed '/^[[:space:]]*$/d' | sort -V)

if [[ "${DRY_RUN:-false}" != "true" && ( "${FFUF_OUTFORMAT}" == "json" || "${FFUF_OUTFORMAT}" == "all" ) ]]; then
    : >"${FFUF_DIR}/all.jsonl"
    : >"${FFUF_DIR}/hits.txt"
    while IFS= read -r -d '' jf; do
        append_json_to_jsonl "$jf" "${FFUF_DIR}/all.jsonl" '.results[]?'
    done < <(find "$FFUF_DIR" -maxdepth 1 -type f -name '*.json' -print0)
    if [[ -s "${FFUF_DIR}/all.jsonl" && -n "${JQ:-}" && -x "$JQ" ]]; then
        # shellcheck disable=SC2016
        "$JQ" -r '[(.status // "-" | tostring), (.length // "-" | tostring), (.url // ""), (if (.redirectlocation // "") != "" then "-> " + .redirectlocation else empty end)] | join("\t")' \
            "${FFUF_DIR}/all.jsonl" | sort -u >"${FFUF_DIR}/hits.txt" 2>/dev/null || true
    fi
    if [[ "${FFUF_HTML:-false}" == "true" ]]; then
        write_ffuf_html_report "${FFUF_DIR}/all.jsonl" "${FFUF_DIR}/report.html" "vide.sh - ffuf Directory Report" "false"
    fi
fi
# epilog
COUNTER=1
