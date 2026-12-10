# ---= testssl.sh SSL/TLS compliance scans =---
printf "${OP}${IN}%s:${RST}\n" "$(basename "${BASH_SOURCE[0]}")"

if ! require_bin "$TESTSSL" "testssl.sh"; then
    return 0
fi

mkdir -p "$TESTSSL_DIR" "$TESTSSL_TMP"
: >"$TESTSSL_ERRORS"

testssl_extra=()
if [[ -n "${TESTSSL_EXTRA_OPTS:-}" ]]; then
    read -r -a testssl_extra <<<"$TESTSSL_EXTRA_OPTS"
fi

while IFS= read -r TARGET; do
    [[ -z "$TARGET" || "$TARGET" == \#* ]] && continue
    [[ "$SKIP_MODULE" == "true" ]] && break

    parse "$TARGET"
    [[ "$PORT" -eq 0 ]] && PORT=443
    host_slug="$(sanitize_filename "${IP}_${PORT}")"
    target_tmp="${TESTSSL_TMP}/${host_slug}"
    mkdir -p "$target_tmp"

    l2 "testssl.sh scan (${IP}:${PORT})"

    run_cmd "$TESTSSL" "${testssl_extra[@]}" \
        --logfile "${target_tmp}/${host_slug}.log" \
        -oJ "${target_tmp}/${host_slug}.json" \
        "${IP}:${PORT}" || true

    if [[ "${DRY_RUN:-false}" != "true" ]]; then
        shopt -s nullglob
        json_files=("${target_tmp}"/*.json)
        shopt -u nullglob

        if [[ "${#json_files[@]}" -eq 0 ]]; then
            printf '%s:%s\n' "$IP" "$PORT" >>"$TESTSSL_ERRORS"
        else
            for jf in "${json_files[@]}"; do
                if grep -q "Scan interrupted" "$jf" 2>/dev/null; then
                    printf '%s:%s\n' "$IP" "$PORT" >>"$TESTSSL_ERRORS"
                    break
                elif [[ -n "${JQ:-}" && -x "$JQ" ]]; then
                    sev="$("$JQ" -r '.scanResult[]?.severity // empty' "$jf" 2>/dev/null | head -n1)"
                    if [[ -n "$sev" && "$sev" != "null" ]]; then
                        printf '%s:%s\n' "$IP" "$PORT" >>"$TESTSSL_ERRORS"
                        break
                    fi
                fi
            done
        fi

        find "$target_tmp" -type f -exec cp '{}' "$TESTSSL_DIR/" \;
    fi

    rm -rf "$target_tmp"
    ((COUNTER++))
    unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL host_slug target_tmp json_files jf sev
done < <(grep -v '^[[:space:]]*#' "$TARGETS_FILE" | sed '/^[[:space:]]*$/d' | sort -V)

if [[ "${DRY_RUN:-false}" != "true" ]]; then
    : >"${TESTSSL_DIR}/all.jsonl"
    while IFS= read -r -d '' jf; do
        append_json_to_jsonl "$jf" "${TESTSSL_DIR}/all.jsonl" '.'
    done < <(find "$TESTSSL_DIR" -maxdepth 1 -type f -name '*.json' -print0)
fi

unset testssl_extra
# epilog
COUNTER=1
if [[ -s "$TESTSSL_ERRORS" ]]; then
    sort -u -o "$TESTSSL_ERRORS" "$TESTSSL_ERRORS"
    printf "${EP}some errors while scanning targets were encountered (%s).\n" "$TESTSSL_ERRORS"
    cat "$TESTSSL_ERRORS"
fi
