# ---= deploy nuclei scans (single-pass -l with JSONL + req/resp) =---
# shellcheck disable=SC2034
printf "${OP}${IN}%s scans:${RST}\n" "$(basename "${BASH_SOURCE[0]}")"

if ! require_bin "$NUCLEI" "nuclei"; then
    return 0
fi

mkdir -p "$NUCLEI_DIR"

nuclei_targets="${TMP_DIR}/nuclei_targets.txt"
grep -v '^[[:space:]]*#' "$TARGETS_FILE" | sed '/^[[:space:]]*$/d' | sort -u -V >"$nuclei_targets" || true

nuclei_txt="${NUCLEI_DIR}/findings.txt"
nuclei_jsonl="${NUCLEI_DIR}/findings.jsonl"

nuclei_cmd=(
    "$NUCLEI" -l "$nuclei_targets"
    -no-interactsh -irr -stats
    -concurrency "${NUCLEI_CONCURRENCY:-25}"
    -bulk-size "${NUCLEI_BULK_SIZE:-25}" -nmhe
    -timeout "${NUCLEI_TIMEOUT:-5}"
    -ss host-spray -no-stdin
    -o "$nuclei_txt"
    -jle "$nuclei_jsonl"
)

# Only disable internal httpx probing when httpx already normalized URLs
[[ -n "${DO_HTTPX:-}" ]] && nuclei_cmd+=(-nh)

if [[ -n "${NUCLEI_TEMPLATES:-}" && -d "$NUCLEI_TEMPLATES" ]]; then
    nuclei_cmd+=(-templates "$NUCLEI_TEMPLATES")
fi
[[ -n "${NUCLEI_SEVERITY:-}" ]] && nuclei_cmd+=(-severity "$NUCLEI_SEVERITY")
[[ -n "${NUCLEI_EXCLUDE_TAGS:-}" ]] && nuclei_cmd+=(-etags "$NUCLEI_EXCLUDE_TAGS")
if [[ -n "${NUCLEI_EXTRA_OPTS:-}" ]]; then
    read -r -a nuclei_extra <<<"$NUCLEI_EXTRA_OPTS"
    nuclei_cmd+=("${nuclei_extra[@]}")
fi
[[ -n "${RATE_LIMIT:-}" ]] && nuclei_cmd+=(-rate-limit "$RATE_LIMIT")
[[ -n "${CUSTOM_HEADER:-}" ]] && nuclei_cmd+=(-H "$CUSTOM_HEADER")
[[ -n "${PROXY:-}" ]] && nuclei_cmd+=(-proxy "$PROXY")

TARGET="${NUM_WS} targets (${nuclei_targets})"
l2 "nuclei scan on"
run_cmd "${nuclei_cmd[@]}" || true

unset nuclei_cmd nuclei_extra nuclei_targets nuclei_txt nuclei_jsonl TARGET
# epilog
COUNTER=1
