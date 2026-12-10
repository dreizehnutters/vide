# ---= extended nmap NSE script scans =---
# shellcheck disable=SC2034
printf '%b%bextended nmap script scans:%b\n' "$OP" "$IN" "$RST"

if ! require_bin "$NMAP" "nmap"; then
    return 0
fi

mkdir -p "$NMAP_DIR"

while IFS= read -r NMAP_STRING; do
    [[ -z "$NMAP_STRING" || "$NMAP_STRING" == \#* ]] && continue
    [[ "$SKIP_MODULE" == "true" ]] && break

    TARGET="$NMAP_STRING"
    dissect "$NMAP_STRING"
    if [[ "$CONF" -gt 3 || -n "${FORCE_EXEC:-}" ]]; then
        l2 "${IP}:${PORT} script scanning on: ${SVC} (conf=${CONF})"
        if [[ "${DRY_RUN:-false}" == "true" ]]; then
            log "nsePP.sh target=${IP}:${PORT} svc=${SVC} conf=${CONF}"
            printf "\t${QP}[DRY-RUN] nsePP.sh for %s:%s (svc=%s, conf=%s)\n" "$IP" "$PORT" "$SVC" "$CONF"
        else
            log "nsePP.sh target=${IP}:${PORT} svc=${SVC} conf=${CONF}"
            OUT_PATH="$NMAP_DIR"
            # shellcheck source=/dev/null
            source "${MODULE_PATH}/nsePP.sh"
        fi
    else
        printf "\t${QP}confidence is low for: %s on %s:%s (conf=%s; use --force)\n" "$SVC" "$IP" "$PORT" "$CONF"
    fi

    ((COUNTER++))
    unset IP PORT CONF SVC TARGET
done < <(grep -v '^[[:space:]]*#' "$TARGETS_FILE" | sed '/^[[:space:]]*$/d')

# epilog
COUNTER=1
