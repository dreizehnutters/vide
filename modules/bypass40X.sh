# ---= 40X bypass checks =---
# shellcheck disable=SC2034
printf "${OP}${IN}%s 40X scan:${RST}\n" "$(basename "${BASH_SOURCE[0]}")"

if ! require_bin "$BYP4" "byp4xx"; then
    return 0
fi

mkdir -p "$BYP4_DIR"

# Build eligible 40X bypass candidates:
# - Include any 401/403 URLs discovered by httpx or ffuf
# - Include URLs from $TARGETS_FILE ONLY when they carry a non-empty path
#   (passing path-less root URLs to byp4xx causes its case/path mutator to mutate
#    the host/IP itself and send traffic to out-of-scope addresses).
byp4_raw="${TMP_DIR}/byp4xx_raw.txt"
byp4_eligible="${TMP_DIR}/byp4xx_eligible.txt"
: >"$byp4_raw"
: >"$byp4_eligible"

if [[ -n "${JQ:-}" && -x "$JQ" ]]; then
    if [[ -s "${HTTPX_JSONL:-}" ]]; then
        "$JQ" -r 'select((.failed // false) == false and ((.status_code // 0) == 401 or (.status_code // 0) == 403)) | .url // empty' \
            "$HTTPX_JSONL" >>"$byp4_raw" 2>/dev/null || true
    fi
    if [[ -s "${FFUF_DIR}/all.jsonl" ]]; then
        "$JQ" -r 'select((.status // 0) == 401 or (.status // 0) == 403) | .url // empty' \
            "${FFUF_DIR}/all.jsonl" >>"$byp4_raw" 2>/dev/null || true
    fi
fi

grep -v '^[[:space:]]*#' "$TARGETS_FILE" | sed '/^[[:space:]]*$/d' >>"$byp4_raw" || true
sort -u -V -o "$byp4_raw" "$byp4_raw"

skipped_root=0
while IFS= read -r cand; do
    [[ -z "$cand" ]] && continue
    parse "$cand"
    if [[ -z "$URL_PATH" || "$URL_PATH" == "/" ]]; then
        ((skipped_root++))
    else
        printf '%s\n' "$cand" >>"$byp4_eligible"
    fi
    unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL
done <"$byp4_raw"

if [[ "$skipped_root" -gt 0 ]]; then
    printf "\t${QP}skipped %s path-less root URL(s) for byp4xx (prevents host/IP mutation)\n" "$skipped_root" >&2
fi

if [[ ! -s "$byp4_eligible" ]]; then
    printf '\t%bno path URLs or 401/403 endpoints to test with byp4xx (skipping)\n' "$QP"
else
    NUM_WS="$(count_lines "$byp4_eligible")"
    while IFS= read -r TARGET; do
        [[ -z "$TARGET" || "$TARGET" == \#* ]] && continue
        [[ "$SKIP_MODULE" == "true" ]] && break

        parse "$TARGET"
        mkdir -p "${BYP4_DIR}/${PROTO}"
        l2 "40X bypass scan"

        byp_cmd=("$BYP4" --all -t "$THREADS")
        [[ -n "${CUSTOM_HEADER:-}" ]] && byp_cmd+=(-H "$CUSTOM_HEADER")
        if [[ -n "${PROXY:-}" ]]; then
            byp_proxy="${PROXY#*://}"
            byp_cmd+=(-x "${byp_proxy%/}")
        fi
        byp_cmd+=("$TARGET")

        run_cmd_tee "${BYP4_DIR}/${PROTO}/${FILE_NAME}.txt" -- "${byp_cmd[@]}" || true

        ((COUNTER++))
        unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL byp_cmd byp_proxy
    done <"$byp4_eligible"
fi

unset byp4_raw byp4_eligible skipped_root cand
# epilog
COUNTER=1
