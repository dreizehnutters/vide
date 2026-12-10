# ---= katana + subjs JS crawl =---
printf "${OP}${IN}%s JS crawl:${RST}\n" "$(basename "${BASH_SOURCE[0]}")"

if ! require_bin "$KATANA" "katana"; then
    return 0
fi
if ! require_bin "$SUBJS" "subjs"; then
    return 0
fi

mkdir -p "$SUBJS_DIR"

while IFS= read -r TARGET; do
    [[ -z "$TARGET" || "$TARGET" == \#* ]] && continue
    [[ "$SKIP_MODULE" == "true" ]] && break

    parse "$TARGET"
    l2 "js crawl of:"

    js_out="${SUBJS_DIR}/${FILE_NAME}.txt"
    katana_cmd=("$KATANA" -u "$TARGET" -hl -nos -jc -silent -aff -kf "all,robotstxt,sitemapxml" -p 50)
    [[ -n "${PROXY:-}" ]] && katana_cmd+=(-proxy "$PROXY")
    [[ -n "${CUSTOM_HEADER:-}" ]] && katana_cmd+=(-H "$CUSTOM_HEADER")

    pipe_desc="$(format_cmd "${katana_cmd[@]}") | $(format_cmd "$SUBJS") | sort -u > $(printf '%q' "$js_out")"
    log "$pipe_desc"
    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        printf "\t${QP}[DRY-RUN] %s\n" "$pipe_desc"
    else
        "${katana_cmd[@]}" | "$SUBJS" | sort -u >"$js_out" || true
    fi

    ((COUNTER++))
    unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL js_out katana_cmd pipe_desc
done < <(grep -v '^[[:space:]]*#' "$TARGETS_FILE" | sed '/^[[:space:]]*$/d' | sort -V)

# epilog
COUNTER=1
