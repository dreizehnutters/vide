# ---= SNMP community discovery & bounded OID triage (onesixtyone + snmpwalk) =---
# shellcheck disable=SC2034
printf '%b%b%s (SNMP community + sys/route walk):%b\n' "$OP" "$IN" "$(basename "${BASH_SOURCE[0]}")" "$RST"

if ! require_bin "$SNMPWALK" "snmpwalk"; then
    return 0
fi

mkdir -p "$SNMP_DIR"
: >"${SNMP_DIR}/all.jsonl"

snmp_list="${TMP_DIR}/snmp_run_targets.txt"
: >"$snmp_list"
if [[ "${HAS_NMAP_META:-false}" == "true" && -z "${FORCE_EXEC:-}" && -f "${SNMP_TARGETS_FILE:-}" ]]; then
    cp "$SNMP_TARGETS_FILE" "$snmp_list"
else
    grep -v '^[[:space:]]*#' "$RAW_TARGETS_FILE" | sed '/^[[:space:]]*$/d' | sort -u -V >"$snmp_list" || true
fi

if [[ ! -s "$snmp_list" ]]; then
    printf '\t%bno SNMP (udp/161) targets found (use --force to probe all hosts)\n' "$QP"
    unset snmp_list
    COUNTER=1
    return 0
fi

snmp_comm_file="${TMP_DIR}/snmp_communities.txt"
tr ',' '\n' <<<"${SNMP_COMMUNITIES:-public,private}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//;/^$/d' >"$snmp_comm_file"

NUM_WS="$(count_lines "$snmp_list")"
COUNTER=1

while IFS= read -r TARGET; do
    [[ -z "$TARGET" || "$TARGET" == \#* ]] && continue
    [[ "$SKIP_MODULE" == "true" ]] && break

    parse "$TARGET"
    [[ "$PORT" -eq 0 ]] && PORT=161
    raw_host="$(strip_brackets "$IP")"
    mapped_ip="$(lookup_host_ip "$raw_host")"
    # Prefer resolved/mapped IP if PTR does not resolve locally
    if [[ -n "$mapped_ip" && "$mapped_ip" != "$raw_host" ]] && ! getent ahosts "$raw_host" >/dev/null 2>&1; then
        raw_host="$(strip_brackets "$mapped_ip")"
    fi
    target_disp="$(format_host_port "$raw_host" "$PORT")"
    host_slug="$(sanitize_filename "${raw_host}_${PORT}")"
    out_file="${SNMP_DIR}/${host_slug}.txt"

    if is_ipv6 "$raw_host"; then
        snmp_agent="udp6:[${raw_host}]:${PORT}"
    else
        snmp_agent="${raw_host}:${PORT}"
    fi

    l2 "snmp triage (${target_disp})"

    # Optional fast community discovery with onesixtyone (IPv4 port 161 only)
    found_comms=()
    if [[ -n "${ONESIXTYONE:-}" && -x "$ONESIXTYONE" && "$PORT" -eq 161 ]] && ! is_ipv6 "$raw_host"; then
        o161_out="${TMP_DIR}/o161_${host_slug}.txt"
        run_cmd_out "$o161_out" -- "$ONESIXTYONE" -c "$snmp_comm_file" "$raw_host" || true
        if [[ "${DRY_RUN:-false}" != "true" && -s "$o161_out" ]]; then
            while IFS= read -r comm_match; do
                [[ -n "$comm_match" ]] && found_comms+=("$comm_match")
            done < <(sed -n 's/.*\[\([^]]*\)\].*/\1/p' "$o161_out" | sort -u)
        fi
        unset o161_out
    fi

    # Fallback: try configured communities directly if onesixtyone was absent/IPv6/dry-run
    if [[ "${#found_comms[@]}" -eq 0 ]]; then
        while IFS= read -r c; do
            [[ -n "$c" ]] && found_comms+=("$c")
        done <"$snmp_comm_file"
    fi

    : >"$out_file"
    matched_comm=""
    for comm in "${found_comms[@]}"; do
        [[ "$SKIP_MODULE" == "true" ]] && break
        sys_tmp="${TMP_DIR}/snmp_sys_${host_slug}.txt"
        run_cmd_out "$sys_tmp" -- \
            "$SNMPWALK" -v2c -c "$comm" -t "${SNMP_TIMEOUT:-3}" -r 1 "$snmp_agent" 1.3.6.1.2.1.1 || true

        if [[ "${DRY_RUN:-false}" == "true" ]]; then
            run_cmd "$SNMPWALK" -v2c -c "$comm" -t "${SNMP_TIMEOUT:-3}" -r 1 "$snmp_agent" 1.3.6.1.2.1.4.20 || true
            run_cmd "$SNMPWALK" -v2c -c "$comm" -t "${SNMP_TIMEOUT:-3}" -r 1 "$snmp_agent" 1.3.6.1.2.1.4.21 || true
            break
        fi

        if [[ -s "$sys_tmp" ]] && grep -qE 'SNMPv2-MIB|iso\.3\.6\.1\.2\.1\.1|STRING:|OID:' "$sys_tmp" 2>/dev/null; then
            matched_comm="$comm"
            {
                printf '=== target=%s community=%s ===\n' "$target_disp" "$comm"
                printf -- '--- system (1.3.6.1.2.1.1) ---\n'
                cat "$sys_tmp"
                printf -- '--- ipAddrTable (1.3.6.1.2.1.4.20) ---\n'
            } >>"$out_file"
            run_cmd "$SNMPWALK" -v2c -c "$comm" -t "${SNMP_TIMEOUT:-3}" -r 1 "$snmp_agent" 1.3.6.1.2.1.4.20 >>"$out_file" 2>/dev/null || true
            printf -- '--- ipRouteTable (1.3.6.1.2.1.4.21) ---\n' >>"$out_file"
            run_cmd "$SNMPWALK" -v2c -c "$comm" -t "${SNMP_TIMEOUT:-3}" -r 1 "$snmp_agent" 1.3.6.1.2.1.4.21 >>"$out_file" 2>/dev/null || true
            break
        fi
        unset sys_tmp
    done

    if [[ "${DRY_RUN:-false}" != "true" && -n "$matched_comm" && -s "$out_file" && -n "${JQ:-}" && -x "$JQ" ]]; then
        sys_descr="$(grep -m1 -E 'sysDescr|\.1\.3\.6\.1\.2\.1\.1\.1\.0' "$out_file" | sed -E 's/^[^=]*=[[:space:]]*(STRING:[[:space:]]*)?//' || true)"
        sys_loc="$(grep -m1 -E 'sysLocation|\.1\.3\.6\.1\.2\.1\.1\.6\.0' "$out_file" | sed -E 's/^[^=]*=[[:space:]]*(STRING:[[:space:]]*)?//' || true)"
        # shellcheck disable=SC2016
        "$JQ" -cn \
            --arg target "$target_disp" \
            --arg community "$matched_comm" \
            --arg sys_descr "$sys_descr" \
            --arg sys_location "$sys_loc" \
            --arg output "$(cat "$out_file")" \
            '{target:$target, protocol:"snmp", community:$community, sys_descr:$sys_descr, sys_location:$sys_location, output:$output}' \
            >>"${SNMP_DIR}/all.jsonl" 2>/dev/null || true
        unset sys_descr sys_loc
    fi

    ((COUNTER++))
    unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL raw_host mapped_ip target_disp host_slug out_file snmp_agent found_comms matched_comm comm
done <"$snmp_list"

unset snmp_list snmp_comm_file
# epilog
COUNTER=1
