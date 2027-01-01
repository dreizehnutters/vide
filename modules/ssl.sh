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

    # Accept both raw host:port and `nex tls` / `testssl.sh --file` lines (`--starttls <proto> host:port`)
    starttls_proto=""
    target_raw="$TARGET"
    if [[ "$target_raw" =~ ^--starttls[[:space:]]+([^[:space:]]+)[[:space:]]+(.+)$ ]]; then
        starttls_proto="${BASH_REMATCH[1]}"
        target_raw="${BASH_REMATCH[2]}"
    fi

    parse "$target_raw"
    [[ "$PORT" -eq 0 ]] && PORT=443
    if [[ -z "$starttls_proto" ]]; then
        starttls_proto="$(detect_starttls_proto "$PORT" "" "")"
    fi
    scan_host="$(strip_brackets "$IP")"
    target_spec="$(format_host_port "$scan_host" "$PORT")"
    host_slug="$(sanitize_filename "${scan_host}_${PORT}${starttls_proto:+_${starttls_proto}}")"
    target_tmp="${TESTSSL_TMP}/${host_slug}"
    mkdir -p "$target_tmp"

    target_opts=("${testssl_extra[@]}")
    if is_ipv6 "$scan_host"; then
        has_v6="false"
        for opt in "${target_opts[@]}"; do
            [[ "$opt" == "-6" ]] && has_v6="true"
        done
        [[ "$has_v6" == "false" ]] && target_opts=(-6 "${target_opts[@]}")
        unset has_v6
    fi
    if [[ -n "$starttls_proto" ]]; then
        target_opts+=(--starttls "$starttls_proto")
    fi

    if [[ -n "$starttls_proto" ]]; then
        l2 "testssl.sh scan (--starttls ${starttls_proto} ${target_spec})"
    else
        l2 "testssl.sh scan (${target_spec})"
    fi

    run_cmd "$TESTSSL" "${target_opts[@]}" \
        --logfile "${target_tmp}/${host_slug}.log" \
        -oJ "${target_tmp}/${host_slug}.json" \
        "$target_spec" || true

    # If PTR hostname failed local DNS resolution, retry with its XML IP address
    if [[ "${DRY_RUN:-false}" != "true" && -f "${target_tmp}/${host_slug}.log" ]] \
        && grep -qiE "Unable to open a socket|No IPv4/IPv6 address|cannot resolve|Can't resolve" "${target_tmp}/${host_slug}.log" 2>/dev/null; then
        mapped_ip="$(lookup_host_ip "$scan_host")"
        if [[ -n "$mapped_ip" && "$mapped_ip" != "$scan_host" ]]; then
            printf "\t${EP}DNS lookup failed for '%s'; retrying testssl.sh via IP %s\n" "$scan_host" "$mapped_ip" >&2
            rm -rf "${target_tmp:?}"/*
            target_spec="$(format_host_port "$mapped_ip" "$PORT")"
            target_opts=("${testssl_extra[@]}")
            is_ipv6 "$mapped_ip" && target_opts=(-6 "${target_opts[@]}")
            [[ -n "$starttls_proto" ]] && target_opts+=(--starttls "$starttls_proto")
            run_cmd "$TESTSSL" "${target_opts[@]}" \
                --logfile "${target_tmp}/${host_slug}.log" \
                -oJ "${target_tmp}/${host_slug}.json" \
                "$target_spec" || true
        fi
        unset mapped_ip
    fi

    if [[ "${DRY_RUN:-false}" != "true" ]]; then
        shopt -s nullglob
        json_files=("${target_tmp}"/*.json)
        shopt -u nullglob

        if [[ "${#json_files[@]}" -eq 0 ]]; then
            printf '%s\n' "$target_spec" >>"$TESTSSL_ERRORS"
        else
            for jf in "${json_files[@]}"; do
                if grep -q "Scan interrupted" "$jf" 2>/dev/null; then
                    printf '%s\n' "$target_spec" >>"$TESTSSL_ERRORS"
                    break
                elif [[ -n "${JQ:-}" && -x "$JQ" ]]; then
                    sev="$("$JQ" -r '.scanResult[]?.severity // empty' "$jf" 2>/dev/null | head -n1)"
                    if [[ -n "$sev" && "$sev" != "null" ]]; then
                        printf '%s\n' "$target_spec" >>"$TESTSSL_ERRORS"
                        break
                    fi
                fi
            done
        fi

        find "$target_tmp" -type f -exec cp '{}' "$TESTSSL_DIR/" \;
    fi

    rm -rf "$target_tmp"
    ((COUNTER++))
    unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL starttls_proto target_raw scan_host target_spec target_opts host_slug target_tmp json_files jf sev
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
