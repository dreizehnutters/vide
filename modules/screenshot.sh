# ---= take screenshots of web servers using gowitness v3 =---
# shellcheck disable=SC2034
printf "${OP}${IN}%s gathering (gowitness):${RST}\n" "$(basename "${BASH_SOURCE[0]}")"

if ! require_bin "$GOWITNESS" "gowitness"; then
    return 0
fi

mkdir -p "$SCREENSHOT_DIR"

gw_cmd=(
    "$GOWITNESS" scan file
    -f "$TARGETS_FILE"
    --screenshot-path "$SCREENSHOT_DIR"
    --threads "${GOWITNESS_THREADS:-6}"
    --timeout "${SS_TIMEOUT:-30}"
    --write-db
    --write-db-uri "sqlite://${SCREENSHOT_DIR}/gowitness.sqlite3"
    --write-jsonl
    --write-jsonl-file "${SCREENSHOT_DIR}/gowitness.jsonl"
)

[[ -n "${GOWITNESS_DRIVER:-}" ]] && gw_cmd+=(--driver "$GOWITNESS_DRIVER")
[[ -n "${SCAN_HEADER:-}" ]] && gw_cmd+=(--chrome-user-agent "$SCAN_HEADER")
[[ -n "${CUSTOM_HEADER:-}" ]] && gw_cmd+=(--chrome-header "$CUSTOM_HEADER")
[[ -n "${PROXY:-}" ]] && gw_cmd+=(--chrome-proxy "$PROXY")

run_cmd "${gw_cmd[@]}" || true
unset gw_cmd
# epilog
COUNTER=1
