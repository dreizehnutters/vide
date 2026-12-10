# ---= 40X bypass checks =---
printf "${OP}${IN}%s 40X scan:${RST}\n" "$(basename "${BASH_SOURCE[0]}")"

if ! require_bin "$BYP4" "byp4xx"; then
    return 0
fi

mkdir -p "$BYP4_DIR"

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
done < <(grep -v '^[[:space:]]*#' "$TARGETS_FILE" | sed '/^[[:space:]]*$/d' | sort -V)

# epilog
COUNTER=1
