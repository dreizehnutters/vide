#!/usr/bin/env bash
# shellcheck disable=SC2034
set -uo pipefail

SCRIPTPATH="$(dirname "$(realpath "$0")")"
MODULE_PATH="${SCRIPTPATH}/modules"

if [[ -f "${SCRIPTPATH}/colors.sh" ]]; then
    # shellcheck source=/dev/null
    source "${SCRIPTPATH}/colors.sh"
else
    printf "'%s/colors.sh' could not be located\n" "$SCRIPTPATH" >&2
    exit 1
fi

# shellcheck source=/dev/null
source "${SCRIPTPATH}/utils.sh"

# ---= defaults & CLI state =---
OUT_DIR="${PWD}/vide_runs"
DO_HTTPX="true"
DO_CRAWL="true"
DRY_RUN="false"
CHECK_INSTALL=""
USE_CC=""
CUSTOM_CONFIG=""
RAW_INPUT_ARG=""
HTTP_ONLY=""
HTTPS_ONLY=""
FORCE_EXEC=""
HAS_NMAP_META="false"

# CLI overrides (applied after config.sh loads)
CLI_NO_BANNER=""
CLI_PROXY=""
CLI_THREADS=""
CLI_RATE_LIMIT=""
CLI_HEADER=""
CLI_WORDLIST=""
CLI_SSH_POLICY=""
CLI_PREFER_IP=""
CLI_VHOST_DOMAIN=""
CLI_FFUF_HTML=""

# ---= argument parser =---
if [[ $# -eq 0 && -t 0 ]]; then
    display_help
    exit 1
fi

while [[ $# -gt 0 ]]; do
    case "$1" in
        -sp) DO_HTTPX="" ;;
        -sc) DO_CRAWL="" ;;
        --http-only) HTTP_ONLY="true" ;;
        --https-only) HTTPS_ONLY="true" ;;
        -es) DO_SCREENSHOTS="true" ;;
        -ew) DO_WHATWEB="true" ;;
        -eu) DO_NUCLEI="true" ;;
        -ef) DO_FFUF="true" ;;
        -ev) DO_VIRTUAL="true" ;;
        -ej) DO_SUBJS="true" ;;
        -eb) DO_404="true" ;;
        --all)
            DO_SCREENSHOTS="true"
            DO_WHATWEB="true"
            DO_NUCLEI="true"
            DO_FFUF="true"
            DO_VIRTUAL="true"
            DO_SUBJS="true"
            DO_404="true"
            ;;
        -en) DO_NMAP="true" ;;
        -el) DO_TESTSSL="true" ;;
        -eh) DO_SSHAUDIT="true" ;;
        -eg|--snmp) DO_SNMP="true" ;;
        -eN|--net-nuclei) DO_NUCLEI_NET="true" ;;
        --force) FORCE_EXEC="true" ;;
        --dry-run) DRY_RUN="true" ;;
        --no-banner) CLI_NO_BANNER="true" ;;
        --verify) CHECK_INSTALL="true" ;;
        -c|--config)
            [[ $# -lt 2 ]] && error "Missing argument for $1"
            USE_CC="true"
            CUSTOM_CONFIG="$2"
            shift
            ;;
        -o|--out-dir)
            [[ $# -lt 2 ]] && error "Missing argument for $1"
            OUT_DIR="$2"
            shift
            ;;
        --proxy)
            [[ $# -lt 2 ]] && error "Missing argument for $1"
            CLI_PROXY="$2"
            shift
            ;;
        --threads)
            [[ $# -lt 2 ]] && error "Missing argument for $1"
            [[ ! "$2" =~ ^[0-9]+$ ]] && error "--threads requires a positive integer"
            CLI_THREADS="$2"
            shift
            ;;
        --rate-limit)
            [[ $# -lt 2 ]] && error "Missing argument for $1"
            [[ ! "$2" =~ ^[0-9]+$ ]] && error "--rate-limit requires a positive integer"
            CLI_RATE_LIMIT="$2"
            shift
            ;;
        --header)
            [[ $# -lt 2 ]] && error "Missing argument for $1"
            CLI_HEADER="$2"
            shift
            ;;
        --wordlist)
            [[ $# -lt 2 ]] && error "Missing argument for $1"
            CLI_WORDLIST="$2"
            shift
            ;;
        --ssh-policy)
            [[ $# -lt 2 ]] && error "Missing argument for $1"
            CLI_SSH_POLICY="$2"
            shift
            ;;
        --prefer-ip)
            CLI_PREFER_IP="true"
            ;;
        --vhost-domain)
            [[ $# -lt 2 ]] && error "Missing argument for $1"
            CLI_VHOST_DOMAIN="$2"
            shift
            ;;
        --ffuf-html)
            CLI_FFUF_HTML="true"
            ;;
        --no-ffuf-html)
            CLI_FFUF_HTML="false"
            ;;
        -h|--help)
            display_help
            exit 0
            ;;
        -*)
            error "Unknown argument: $1"
            ;;
        *)
            if [[ -n "$RAW_INPUT_ARG" ]]; then
                error "Only one input argument should be provided (got '$RAW_INPUT_ARG' and '$1')."
            fi
            RAW_INPUT_ARG="$1"
            ;;
    esac
    shift
done

if [[ -n "$HTTP_ONLY" && -n "$HTTPS_ONLY" ]]; then
    error "--http-only and --https-only cannot be used together."
fi

# ---= load config =---
RUNNING_CONFIG=""
if [[ -n "$USE_CC" ]]; then
    [[ -f "$CUSTOM_CONFIG" ]] && RUNNING_CONFIG="$CUSTOM_CONFIG"
else
    [[ -f "${SCRIPTPATH}/config.sh" ]] && RUNNING_CONFIG="${SCRIPTPATH}/config.sh"
fi

if [[ -n "$RUNNING_CONFIG" ]]; then
    # shellcheck source=/dev/null
    source "$RUNNING_CONFIG"
else
    printf "${EP}no config loaded ('%s' not found)\n" "${CUSTOM_CONFIG:-${SCRIPTPATH}/config.sh}" >&2
    exit 1
fi

# Apply CLI overrides over config.sh values
[[ -n "$CLI_NO_BANNER" ]] && SHOW_BANNER="false"
[[ -n "$CLI_PROXY" ]] && PROXY="$CLI_PROXY"
[[ -n "$CLI_THREADS" ]] && THREADS="$CLI_THREADS"
[[ -n "$CLI_RATE_LIMIT" ]] && RATE_LIMIT="$CLI_RATE_LIMIT"
[[ -n "$CLI_HEADER" ]] && CUSTOM_HEADER="$CLI_HEADER"
[[ -n "$CLI_WORDLIST" ]] && WORDLIST="$CLI_WORDLIST"
[[ -n "$CLI_SSH_POLICY" ]] && SSHAUDIT_POLICY="$CLI_SSH_POLICY"
[[ -n "$CLI_PREFER_IP" ]] && PREFER_IP="true"
[[ -n "$CLI_VHOST_DOMAIN" ]] && VHOST_DOMAIN="$CLI_VHOST_DOMAIN"
[[ -n "$CLI_FFUF_HTML" ]] && FFUF_HTML="$CLI_FFUF_HTML"

# Auto-discover any unset binaries
resolve_all_bins

if [[ -n "$CHECK_INSTALL" ]]; then
    verify_install
    exit 0
fi

# ---= determine input source =---
INPUT_MODE=""
INPUT_VALUE=""
if [[ -n "$RAW_INPUT_ARG" ]]; then
    if [[ -d "$RAW_INPUT_ARG" ]]; then
        INPUT_MODE="xml_dir"
        INPUT_VALUE="$RAW_INPUT_ARG"
    elif [[ -f "$RAW_INPUT_ARG" ]]; then
        if [[ "${RAW_INPUT_ARG##*.}" == "xml" ]]; then
            INPUT_MODE="xml_file"
        else
            INPUT_MODE="list_file"
        fi
        INPUT_VALUE="$RAW_INPUT_ARG"
    else
        INPUT_MODE="direct"
        INPUT_VALUE="$RAW_INPUT_ARG"
    fi
elif [[ ! -t 0 ]]; then
    INPUT_MODE="stdin"
    INPUT_VALUE="$(cat)"
else
    error "No input provided (pass a file/dir/target or pipe via stdin)."
fi

# If only network modules were selected (no web modules), skip web probing/crawling automatically
if has_net_modules && ! has_web_modules; then
    DO_HTTPX=""
    DO_CRAWL=""
fi

# ---= initialize workspace & banner =---
if [[ "${SHOW_BANNER:-true}" == "true" ]]; then
    print_banner
fi

init_workspace
trap cleanUp EXIT

# ---= ingest targets =---
ingest_input "$INPUT_MODE" "$INPUT_VALUE"

CANDIDATES="$(count_lines "$RAW_TARGETS_FILE")"
SNMP_CANDIDATES=0
[[ -f "${SNMP_TARGETS_FILE:-}" ]] && SNMP_CANDIDATES="$(count_lines "$SNMP_TARGETS_FILE")"
if [[ "$CANDIDATES" -eq 0 && "$SNMP_CANDIDATES" -eq 0 ]]; then
    printf '%bno targets found\n' "$EP" >&2
    exit 1
fi

# ---= web discovery pipeline (httpx + katana d0 crawl) =---
if has_web_modules || ! has_net_modules; then
    if [[ -n "$DO_HTTPX" ]]; then
        run_module "httpx.sh"
        if [[ "$DRY_RUN" == "true" && "$(count_lines "$WEB_TARGETS_FILE")" -eq 0 ]]; then
            cp "$RAW_TARGETS_FILE" "$WEB_TARGETS_FILE"
        fi
    else
        cp "$RAW_TARGETS_FILE" "$WEB_TARGETS_FILE"
    fi

    if [[ "$(count_lines "$WEB_TARGETS_FILE")" -eq 0 ]]; then
        printf '%bno web targets found\n' "$EP"
    elif [[ -n "$DO_CRAWL" ]]; then
        if require_bin "$KATANA" "katana"; then
            mkdir -p "$CRAWL_DIR"
            crawl_merged="${CRAWL_DIR}/merged.txt"
            : >"$crawl_merged"
            SKIP_MODULE="false"
            while IFS= read -r target; do
                [[ -z "$target" ]] && continue
                [[ "$SKIP_MODULE" == "true" ]] && break
                crawl_slug="$(sanitize_filename "$target")"
                all_routes="${CRAWL_DIR}/${crawl_slug}_all_routes.txt"
                d0_routes="${CRAWL_DIR}/${crawl_slug}_d0_routes.txt"
                katana_cmd=(
                    "$KATANA" -u "$target" -o "$all_routes"
                    -fr 'mailto:|/static/|\?|\*'
                    -ef "css,txt,md,png,jpeg,jpg,gif"
                    -jc -kf all -s breadth-first -iqp
                )
                [[ -n "${PROXY:-}" ]] && katana_cmd+=(-proxy "$PROXY")
                [[ -n "${CUSTOM_HEADER:-}" ]] && katana_cmd+=(-H "$CUSTOM_HEADER")
                run_cmd "${katana_cmd[@]}" || true

                if [[ -s "$all_routes" ]]; then
                    awk -F'/' 'BEGIN{OFS=FS} {if (NF>=4) NF=4; print}' "$all_routes" \
                        | sed '/\.[a-zA-Z]*$/d' \
                        | sort -u -V >"$d0_routes" || true
                    cat "$d0_routes" >>"$crawl_merged"
                else
                    # Keep the original target so downstream web modules still have it
                    printf '%s\n' "$target" >>"$crawl_merged"
                fi
            done <"$WEB_TARGETS_FILE"

            sort -u -V -o "$crawl_merged" "$crawl_merged"
            if [[ -s "$crawl_merged" ]]; then
                WEB_TARGETS_FILE="$crawl_merged"
                TARGETS_FILE="$WEB_TARGETS_FILE"
            fi
        fi
    fi
fi

# ---= run selected modules =---
run_modules
exit 0
