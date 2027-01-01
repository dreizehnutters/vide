# ---= deploy nuclei network/infrastructure scans on non-HTTP TCP targets =---
# shellcheck disable=SC2034
printf '%b%b%s network/infra scans:%b\n' "$OP" "$IN" "$(basename "${BASH_SOURCE[0]}")" "$RST"

if ! require_bin "$NUCLEI" "nuclei"; then
    return 0
fi

mkdir -p "$NUCLEI_DIR"

# Collect live HTTP/HTTPS host:port authorities so we avoid duplicating -eu web targets
http_auths="${TMP_DIR}/nuclei_http_auths.txt"
: >"$http_auths"
if [[ -s "${WS_FILE:-}" ]]; then
    while IFS= read -r u; do
        [[ -z "$u" ]] && continue
        parse "$u"
        if [[ "$PORT" -gt 0 ]]; then
            format_host_port "$IP" "$PORT" >>"$http_auths"
            printf '\n' >>"$http_auths"
        fi
        unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL
    done <"$WS_FILE"
    sort -u -o "$http_auths" "$http_auths"
fi

net_targets="${NUCLEI_DIR}/net_targets.txt"
: >"$net_targets"
while IFS= read -r raw_t; do
    [[ -z "$raw_t" || "$raw_t" == \#* ]] && continue
    parse "$raw_t"
    [[ "$PORT" -eq 0 ]] && { unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL; continue; }
    hp="$(format_host_port "$IP" "$PORT")"
    # Resolve unresolvable PTR hostnames back to XML IP when available
    raw_h="$(strip_brackets "$IP")"
    mapped_ip="$(lookup_host_ip "$raw_h")"
    resolved_hp="$hp"
    if [[ -n "$mapped_ip" && "$mapped_ip" != "$raw_h" ]] && ! getent ahosts "$raw_h" >/dev/null 2>&1; then
        resolved_hp="$(format_host_port "$mapped_ip" "$PORT")"
    fi
    if [[ -s "$http_auths" ]] && (grep -Fxq "$hp" "$http_auths" || grep -Fxq "$resolved_hp" "$http_auths"); then
        unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL hp raw_h mapped_ip resolved_hp
        continue
    fi
    printf '%s\n' "$resolved_hp" >>"$net_targets"
    unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL hp raw_h mapped_ip resolved_hp
done < <(grep -v '^[[:space:]]*#' "$RAW_TARGETS_FILE" | sed '/^[[:space:]]*$/d' | sort -u -V)

sort -u -V -o "$net_targets" "$net_targets"
net_target_cnt="$(count_lines "$net_targets")"

if [[ "$net_target_cnt" -eq 0 ]]; then
    printf '\t%bno non-HTTP TCP targets left for nuclei network pass (skipping)\n' "$QP"
else
    net_txt="${NUCLEI_DIR}/net_findings.txt"
    net_jsonl="${NUCLEI_DIR}/net_findings.jsonl"

    net_cmd=(
        "$NUCLEI" -l "$net_targets"
        -no-interactsh -irr -stats
        -concurrency "${NUCLEI_CONCURRENCY:-25}"
        -bulk-size "${NUCLEI_BULK_SIZE:-25}" -nmhe
        -timeout "${NUCLEI_TIMEOUT:-5}"
        -ss host-spray -no-stdin
        -o "$net_txt"
        -jle "$net_jsonl"
    )

    if [[ -n "${NUCLEI_TEMPLATES:-}" && -d "$NUCLEI_TEMPLATES" ]]; then
        net_cmd+=(-templates "$NUCLEI_TEMPLATES")
    fi
    [[ -n "${NUCLEI_SEVERITY:-}" ]] && net_cmd+=(-severity "$NUCLEI_SEVERITY")
    [[ -n "${NUCLEI_EXCLUDE_TAGS:-}" ]] && net_cmd+=(-etags "$NUCLEI_EXCLUDE_TAGS")
    if [[ -n "${NUCLEI_NET_EXTRA_OPTS:-}" ]]; then
        read -r -a net_extra <<<"$NUCLEI_NET_EXTRA_OPTS"
        net_cmd+=("${net_extra[@]}")
    else
        net_cmd+=(-type network)
    fi
    [[ -n "${RATE_LIMIT:-}" ]] && net_cmd+=(-rate-limit "$RATE_LIMIT")
    [[ -n "${PROXY:-}" ]] && net_cmd+=(-proxy "$PROXY")

    NUM_WS="$net_target_cnt"
    TARGET="${net_target_cnt} targets (${net_targets})"
    l2 "nuclei network scan on"
    run_cmd "${net_cmd[@]}" || true
    unset net_cmd net_extra net_txt net_jsonl TARGET
fi

unset http_auths net_targets net_target_cnt raw_t u
# epilog
COUNTER=1
