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
    host_slug="$(sanitize_filename "${IP}_${PORT}")"
    l2 "ssh-audit scan"

    # Standard verbose text and JSON audit
    run_cmd_tee "${SSHAUDIT_DIR}/${host_slug}.txt" -- \
        "$SSHAUDIT" "${ssh_extra[@]}" -v -p "$PORT" "$IP" || true
    run_cmd_out "${SSHAUDIT_DIR}/${host_slug}.json" -- \
        "$SSHAUDIT" "${ssh_extra[@]}" -jj -p "$PORT" "$IP" || true
    [[ "${DRY_RUN:-false}" != "true" ]] && append_json_to_jsonl "${SSHAUDIT_DIR}/${host_slug}.json" "${SSHAUDIT_DIR}/all.jsonl" '.'

    # Policy compliance check (default: BSI TR-02102-4)
    if [[ "$USE_SSH_POLICY" == "true" ]]; then
        pol_rc=0
        run_cmd_tee "${SSHAUDIT_DIR}/${host_slug}_policy.txt" -- \
            "$SSHAUDIT" "${ssh_extra[@]}" -P "$SSHAUDIT_POLICY" -p "$PORT" "$IP" || pol_rc=$?
        run_cmd_out "${SSHAUDIT_DIR}/${host_slug}_policy.json" -- \
            "$SSHAUDIT" "${ssh_extra[@]}" -jj -P "$SSHAUDIT_POLICY" -p "$PORT" "$IP" || true
        if [[ "$DRY_RUN" != "true" ]]; then
            append_json_to_jsonl "${SSHAUDIT_DIR}/${host_slug}_policy.json" "${SSHAUDIT_DIR}/policy_all.jsonl" '.'
            if [[ "$pol_rc" -eq 0 ]]; then
                printf "\t${OP}policy PASSED for %s:%s\n" "$IP" "$PORT"
            else
                printf "\t${EP}policy FAILED for %s:%s (see %s)\n" "$IP" "$PORT" "${SSHAUDIT_DIR}/${host_slug}_policy.txt"
            fi
        fi
    fi

    ((COUNTER++))
    unset PROTO IP PORT URL_PATH BASE_URL FILE_NAME DO_SSL host_slug pol_rc
done < <(grep -v '^[[:space:]]*#' "$TARGETS_FILE" | sed '/^[[:space:]]*$/d' | sort -V)

unset USE_SSH_POLICY ssh_extra
# epilog
COUNTER=1
