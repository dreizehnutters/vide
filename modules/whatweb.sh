# ---= scan server tech/headers (text + JSONL) =---
printf "${OP}${IN}%s tech scans:${RST}\n" "$(basename "${BASH_SOURCE[0]}")"

if ! require_bin "$WW" "whatweb"; then
    return 0
fi

mkdir -p "$WW_DIR"

while IFS= read -r TARGET; do
    [[ -z "$TARGET" || "$TARGET" == \#* ]] && continue
    [[ "$SKIP_MODULE" == "true" ]] && break

    parse "$TARGET"
    l2 "WhatWeb scan of"
    mkdir -p "${WW_DIR}/${FILE_NAME}"

    ww_cmd=(
        "$WW" "--aggression=${WHATWEB_LEVEL}" "$TARGET"
        "-U=${SCAN_HEADER}"
        "--log-verbose=${WW_DIR}/${FILE_NAME}/deep.log"
        "--log-brief=${WW_DIR}/${FILE_NAME}/brief.log"
        "--log-json=${WW_DIR}/${FILE_NAME}/result.json"
        "--max-threads=${THREADS}"
    )
    [[ -n "${CUSTOM_HEADER:-}" ]] && ww_cmd+=("--header=${CUSTOM_HEADER}")
    if [[ -n "${PROXY:-}" ]]; then
        ww_proxy="${PROXY#*://}"
        ww_cmd+=(--proxy "${ww_proxy%/}")
    fi

    run_cmd "${ww_cmd[@]}" || true

    ((COUNTER++))
    unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL ww_cmd ww_proxy
done < <(grep -v '^[[:space:]]*#' "$TARGETS_FILE" | sed '/^[[:space:]]*$/d' | sort -V)

# epilog: aggregate per-target brief, deep, and JSONL logs
if [[ "${DRY_RUN:-false}" != "true" ]]; then
    for log_type in brief deep; do
        : >"${WW_DIR}/${log_type}_all.log"
        find "$WW_DIR" -mindepth 2 -type f -name "${log_type}.log" -exec cat {} + >>"${WW_DIR}/${log_type}_all.log" 2>/dev/null || true
    done
    : >"${WW_DIR}/all.jsonl"
    while IFS= read -r -d '' jf; do
        append_json_to_jsonl "$jf" "${WW_DIR}/all.jsonl" '.[]? // .'
    done < <(find "$WW_DIR" -mindepth 2 -type f -name 'result.json' -print0)
fi
COUNTER=1
