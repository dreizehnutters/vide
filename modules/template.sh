# ---= module template =---
printf "${OP}${IN}%s template:${RST}\n" "$(basename "${BASH_SOURCE[0]}")"

# if ! require_bin "$MY_TOOL" "my_tool"; then
#     return 0 2>/dev/null || exit 0
# fi
# mkdir -p "$TEMPLATE_DIR"

while IFS= read -r TARGET; do
    [[ -z "$TARGET" || "$TARGET" == \#* ]] && continue
    [[ "$SKIP_MODULE" == "true" ]] && break

    parse "$TARGET"
    l2 "template scan"
    # vvvvvv
    # run_cmd "$MY_TOOL" -u "$TARGET" -o "${TEMPLATE_DIR}/${FILE_NAME}.txt" || true
    # ^^^^^^

    ((COUNTER++))
    unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL
done < <(grep -v '^[[:space:]]*#' "$TARGETS_FILE" | sed '/^[[:space:]]*$/d' | sort -V)

# epilog
COUNTER=1
