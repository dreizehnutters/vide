# ---= ssh-audit scans (with default BSI TR-02102-4 policy support) =---
printf "${OP}${IN}%s:${RST}\n" "$(basename "${BASH_SOURCE[0]}")"

if ! require_bin "$SSHAUDIT" "ssh-audit"; then
    return 0
fi

mkdir -p "$SSHAUDIT_DIR"

USE_SSH_POLICY="false"
if [[ -n "${SSHAUDIT_POLICY:-}" && "${SSHAUDIT_POLICY}" != "none" ]]; then
    if [[ -f "$SSHAUDIT_POLICY" ]]; then
        USE_SSH_POLICY="true"
        printf "\t${OP}using ssh-audit policy file: '%s'\n" "$SSHAUDIT_POLICY"
    elif [[ "$SSHAUDIT_POLICY" != */* && "$SSHAUDIT_POLICY" != *.pol && "$SSHAUDIT_POLICY" != *.txt ]]; then
        # Treat as a built-in ssh-audit policy name (from ssh-audit -L)
        USE_SSH_POLICY="true"
        printf "\t${OP}using built-in ssh-audit policy: '%s'\n" "$SSHAUDIT_POLICY"
    else
        printf "\t${EP}ssh-audit policy file not found: '%s' (running without policy)\n" "$SSHAUDIT_POLICY" >&2
    fi
fi

# Split optional extra SSHAUDIT_CONFIG flags safely
ssh_extra=()
if [[ -n "${SSHAUDIT_CONFIG:-}" ]]; then
    read -r -a ssh_extra <<<"$SSHAUDIT_CONFIG"
fi

while IFS= read -r TARGET; do
    [[ -z "$TARGET" || "$TARGET" == \#* ]] && continue
    [[ "$SKIP_MODULE" == "true" ]] && break

    parse "$TARGET"
    [[ "$PORT" -eq 0 ]] && PORT=22
    raw_host="$(strip_brackets "$IP")"
    target_disp="$(format_host_port "$raw_host" "$PORT")"
    host_slug="$(sanitize_filename "${raw_host}_${PORT}")"
    l2 "ssh-audit scan"

    # Standard verbose text and JSON audit (ssh-audit expects unbracketed IPv6 host + -p PORT)
    run_cmd_tee "${SSHAUDIT_DIR}/${host_slug}.txt" -- \
        "$SSHAUDIT" "${ssh_extra[@]}" -v -p "$PORT" "$raw_host" || true

    # If PTR hostname failed local DNS resolution, retry via XML IP address
    if [[ "${DRY_RUN:-false}" != "true" && -f "${SSHAUDIT_DIR}/${host_slug}.txt" ]] \
        && grep -qiE "Name or service not known|Temporary failure in name resolution" "${SSHAUDIT_DIR}/${host_slug}.txt" 2>/dev/null; then
        mapped_ip="$(lookup_host_ip "$raw_host")"
        if [[ -n "$mapped_ip" && "$mapped_ip" != "$raw_host" ]]; then
            printf "\t${EP}DNS lookup failed for '%s'; retrying ssh-audit via IP %s\n" "$raw_host" "$mapped_ip" >&2
            raw_host="$(strip_brackets "$mapped_ip")"
            target_disp="$(format_host_port "$raw_host" "$PORT")"
            run_cmd_tee "${SSHAUDIT_DIR}/${host_slug}.txt" -- \
                "$SSHAUDIT" "${ssh_extra[@]}" -v -p "$PORT" "$raw_host" || true
        fi
        unset mapped_ip
    fi

    run_cmd_out "${SSHAUDIT_DIR}/${host_slug}.json" -- \
        "$SSHAUDIT" "${ssh_extra[@]}" -jj -p "$PORT" "$raw_host" || true
    [[ "${DRY_RUN:-false}" != "true" ]] && append_json_to_jsonl "${SSHAUDIT_DIR}/${host_slug}.json" "${SSHAUDIT_DIR}/all.jsonl" '.'

    # Skip policy check if target is not speaking SSH / unreachable
    ssh_conn_err="false"
    if [[ "${DRY_RUN:-false}" != "true" && -f "${SSHAUDIT_DIR}/${host_slug}.txt" ]] \
        && grep -qE '^\[exception\]|did not receive banner|connection refused|timed out' "${SSHAUDIT_DIR}/${host_slug}.txt" 2>/dev/null; then
        ssh_conn_err="true"
    fi

    # Policy compliance check (default: BSI TR-02102-4)
    if [[ "$USE_SSH_POLICY" == "true" ]]; then
        if [[ "$ssh_conn_err" == "true" ]]; then
            printf "\t${QP}skipping policy check for %s (not an SSH service or unreachable)\n" "$target_disp"
        else
            pol_rc=0
            run_cmd_tee "${SSHAUDIT_DIR}/${host_slug}_policy.txt" -- \
                "$SSHAUDIT" "${ssh_extra[@]}" -P "$SSHAUDIT_POLICY" -p "$PORT" "$raw_host" || pol_rc=$?
            run_cmd_out "${SSHAUDIT_DIR}/${host_slug}_policy.json" -- \
                "$SSHAUDIT" "${ssh_extra[@]}" -jj -P "$SSHAUDIT_POLICY" -p "$PORT" "$raw_host" || true
            if [[ "$DRY_RUN" != "true" ]]; then
                append_json_to_jsonl "${SSHAUDIT_DIR}/${host_slug}_policy.json" "${SSHAUDIT_DIR}/policy_all.jsonl" '.'
                if [[ "$pol_rc" -eq 0 ]]; then
                    printf "\t${OP}policy PASSED for %s\n" "$target_disp"
                else
                    printf "\t${EP}policy FAILED for %s (see %s)\n" "$target_disp" "${SSHAUDIT_DIR}/${host_slug}_policy.txt"
                fi
            fi
        fi
    fi

    ((COUNTER++))
    unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL raw_host target_disp host_slug pol_rc ssh_conn_err
done < <(grep -v '^[[:space:]]*#' "$TARGETS_FILE" | sed '/^[[:space:]]*$/d' | sort -V)

unset USE_SSH_POLICY ssh_extra
# epilog
COUNTER=1
