# ---= vide.sh core utilities =---
# shellcheck disable=SC2034

SKIP_MODULE="false"
LAST_SIGINT_TS=-10
DRY_RUN="${DRY_RUN:-false}"
COUNTER=1

trap ctrl_c INT

function ctrl_c() {
    local now=$SECONDS
    if (( now - LAST_SIGINT_TS <= 2 )); then
        printf '\n%baborting vide.sh\n' "$EP" >&2
        cleanUp
        exit 130
    fi
    LAST_SIGINT_TS=$now
    SKIP_MODULE="true"
    printf '\n%bskipping current module (press Ctrl-C again within 2s to abort)\n' "$EP" >&2
}

function log() {
    if [[ -n "${CMD_LOG:-}" && -d "$(dirname "$CMD_LOG")" ]]; then
        printf '[%s]\t%s\n' "$(date +%Y-%m-%d_%H:%M:%S)" "$*" >>"$CMD_LOG"
    fi
}

function format_cmd() {
    local out="" arg
    for arg in "$@"; do
        out+="$(printf '%q ' "$arg")"
    done
    printf '%s' "${out% }"
}

function run_cmd() {
    if [[ "$SKIP_MODULE" == "true" ]]; then
        return 130
    fi
    local formatted
    formatted="$(format_cmd "$@")"
    log "$formatted"
    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        printf "\t${QP}[DRY-RUN] %s\n" "$formatted"
        return 0
    fi
    "$@"
}

function run_cmd_out() {
    local outfile="$1"
    shift
    [[ "${1:-}" == "--" ]] && shift
    if [[ "$SKIP_MODULE" == "true" ]]; then
        return 130
    fi
    local formatted
    formatted="$(format_cmd "$@") > $(printf '%q' "$outfile")"
    log "$formatted"
    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        printf "\t${QP}[DRY-RUN] %s\n" "$formatted"
        return 0
    fi
    "$@" >"$outfile"
}

function run_cmd_tee() {
    local outfile="$1"
    shift
    [[ "${1:-}" == "--" ]] && shift
    if [[ "$SKIP_MODULE" == "true" ]]; then
        return 130
    fi
    local formatted
    formatted="$(format_cmd "$@") | tee $(printf '%q' "$outfile")"
    log "$formatted"
    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        printf "\t${QP}[DRY-RUN] %s\n" "$formatted"
        return 0
    fi
    "$@" | tee "$outfile"
}

function require_bin() {
    local bin_path="$1"
    local display_name="$2"
    if [[ -z "$bin_path" || ! -x "$bin_path" ]]; then
        printf "${EP}%s not found (skipping); run 'vide.sh --verify' to check binaries\n" "$display_name" >&2
        return 1
    fi
    return 0
}

function resolve_bin() {
    local var_name="$1"
    local bin_name="$2"
    shift 2
    local current_val="${!var_name:-}"
    if [[ -n "$current_val" ]]; then
        return 0
    fi

    local found=""
    if found="$(command -v "$bin_name" 2>/dev/null)"; then
        printf -v "$var_name" '%s' "$found"
        return 0
    fi

    local gopath_bin="${GOPATH:-${GO_PATH:-${HOME}/go}}/bin"
    local search_dirs=(
        "${HOME}/.pdtm/go/bin"
        "$gopath_bin"
        "${HOME}/go/bin"
        "${HOME}/.local/bin"
        "/usr/local/bin"
        "/usr/bin"
    )
    local dir candidate
    for dir in "${search_dirs[@]}"; do
        candidate="${dir}/${bin_name}"
        if [[ -x "$candidate" ]]; then
            printf -v "$var_name" '%s' "$candidate"
            return 0
        fi
    done

    for candidate in "$@"; do
        if [[ -x "$candidate" ]]; then
            printf -v "$var_name" '%s' "$candidate"
            return 0
        fi
    done
    return 0
}

function resolve_all_bins() {
    resolve_bin NMAP nmap
    resolve_bin XMLS xmlstarlet
    resolve_bin JQ jq
    resolve_bin WW whatweb
    resolve_bin SMBMAP smbmap
    resolve_bin NMBLOOKUP nmblookup
    resolve_bin ENUM4LINUX enum4linux-ng.py "${HOME}/tools/enum4linux-ng/enum4linux-ng.py" "/usr/bin/enum4linux-ng"
    resolve_bin FFUF ffuf
    resolve_bin BYP4 byp4xx
    resolve_bin SUBJS subjs
    resolve_bin HTTPX httpx
    resolve_bin NUCLEI nuclei
    resolve_bin KATANA katana
    resolve_bin GOWITNESS gowitness
    resolve_bin TESTSSL testssl.sh "${HOME}/tools/testssl.sh/testssl.sh" "/usr/bin/testssl"
    resolve_bin SSHAUDIT ssh-audit
    resolve_bin ONESIXTYONE onesixtyone
    resolve_bin SNMPWALK snmpwalk
}

function verify_install() {
    local git_rel
    git_rel="$(git --git-dir "${SCRIPTPATH}/.git" log --format='%h %ci' -1 2>/dev/null | awk '{ print "#"$1 }')"
    printf "running build ${BD}%s${RST}\n" "${git_rel:-unknown}"
    printf "checking config: '%s'\n" "${RUNNING_CONFIG:-none}"

    # ---= env =---
    if [[ -n "${HOME:-}" ]]; then
        printf "${OP}${BD}%-16s${RST} is set to '%s'\n" "HOME" "$HOME"
    else
        printf "${EP}${BD}%-16s${RST} not exported\n" "HOME"
    fi

    local effective_gopath="${GOPATH:-${GO_PATH:-}}"
    if [[ -n "$effective_gopath" ]]; then
        printf "${OP}${BD}%-16s${RST} is set to '%s'\n" "GOPATH" "$effective_gopath"
    else
        printf "${QP}${BD}%-16s${RST} not exported (using fallback ~/go/bin)\n" "GOPATH"
    fi

    printf -- '-%.0s' {1..45}
    printf "\n"

    # ---= bins =---
    local entry label varname val
    local bins=(
        "nmap:NMAP"
        "xmlstarlet:XMLS"
        "jq:JQ"
        "whatweb:WW"
        "ffuf:FFUF"
        "byp4xx:BYP4"
        "subjs:SUBJS"
        "httpx:HTTPX"
        "nuclei:NUCLEI"
        "katana:KATANA"
        "gowitness:GOWITNESS"
        "smbmap:SMBMAP"
        "nmblookup:NMBLOOKUP"
        "enum4linux-ng:ENUM4LINUX"
        "testssl.sh:TESTSSL"
        "ssh-audit:SSHAUDIT"
        "onesixtyone:ONESIXTYONE"
        "snmpwalk:SNMPWALK"
    )
    for entry in "${bins[@]}"; do
        label="${entry%%:*}"
        varname="${entry#*:}"
        val="${!varname:-}"
        if [[ -n "$val" && -x "$val" ]]; then
            printf "${OP}${BD}%-16s${RST} %s\n" "$label" "$val"
        else
            printf "${EP}${BD}%-16s${RST} not found%s\n" "$label" "${val:+ (configured: $val)}"
        fi
    done

    printf -- '-%.0s' {1..45}
    printf "\n"

    # ---= assets =---
    local assets=(
        "wordlist:WORDLIST"
        "vwordlist:VWORDLIST"
        "ssh-policy:SSHAUDIT_POLICY"
    )
    for entry in "${assets[@]}"; do
        label="${entry%%:*}"
        varname="${entry#*:}"
        val="${!varname:-}"
        if [[ -n "$val" && -f "$val" ]]; then
            printf "${OP}${BD}%-16s${RST} %s\n" "$label" "$val"
        elif [[ "$label" == "ssh-policy" && ( -z "$val" || "$val" == "none" ) ]]; then
            printf "${QP}${BD}%-16s${RST} disabled\n" "$label"
        else
            printf "${QP}${BD}%-16s${RST} not found%s\n" "$label" "${val:+ ($val)}"
        fi
    done
}

function init_workspace() {
    RUN_TIMESTAMP="$(date +%Y-%m-%d_%H%M%S)"
    RUN_STARTED_ISO="$(date -Iseconds)"
    PROJECT_DIR="${OUT_DIR:-$PWD/vide_runs}"
    WORK_DIR="${PROJECT_DIR}/vide_${RUN_TIMESTAMP}"
    if [[ -e "$WORK_DIR" ]]; then
        WORK_DIR="${WORK_DIR}_$$"
    fi
    CMD_LOG="${WORK_DIR}/vide.log"
    TMP_DIR="${WORK_DIR}/tmp"

    mkdir -p "$WORK_DIR" "$TMP_DIR"

    RAW_TARGETS_FILE="${WORK_DIR}/host_port.txt"
    NMAP_META_FILE="${TMP_DIR}/nmap_meta.txt"
    HOST_IP_MAP_FILE="${TMP_DIR}/host_to_ip.tsv"
    TLS_TARGETS_FILE="${TMP_DIR}/tls_targets.txt"
    SSH_TARGETS_FILE="${TMP_DIR}/ssh_targets.txt"
    SNMP_TARGETS_FILE="${TMP_DIR}/snmp_targets.txt"
    WS_FILE="${WORK_DIR}/vide_targets.txt"
    WEB_TARGETS_FILE="$WS_FILE"
    TARGETS_FILE="$WEB_TARGETS_FILE"
    HTTPS_SERVERS="${WORK_DIR}/https_servers.txt"
    HTTP_SERVERS="${WORK_DIR}/http_servers.txt"
    CANDIDATES_FILE="$RAW_TARGETS_FILE"

    # Module directories
    TEMPLATE_DIR="${WORK_DIR}/template"
    BYP4_DIR="${WORK_DIR}/bypass40X"
    NMAP_DIR="${WORK_DIR}/nmap_scripts"
    SCREENSHOT_DIR="${WORK_DIR}/screenshots"
    HTTPX_DIR="${WORK_DIR}/httpx"
    HTTPX_LOG="${HTTPX_DIR}/scan.log"
    HTTPX_JSONL="${HTTPX_DIR}/scan.jsonl"
    WW_DIR="${WORK_DIR}/whatweb"
    NUCLEI_DIR="${WORK_DIR}/nuclei"
    FFUF_DIR="${WORK_DIR}/ffuf"
    VIRTUAL_DIR="${WORK_DIR}/virtual"
    SUBJS_DIR="${WORK_DIR}/subjs"
    TESTSSL_DIR="${WORK_DIR}/testssl"
    TESTSSL_TMP="${TMP_DIR}/testssl"
    TESTSSL_ERRORS="${WORK_DIR}/error_on_testssl_scan.txt"
    SSHAUDIT_DIR="${WORK_DIR}/ssh-audit"
    SNMP_DIR="${WORK_DIR}/snmp"
    CRAWL_DIR="${WORK_DIR}/crawl"
    METHODS="${TMP_DIR}/methods.txt"

    [[ -n "${DO_TEMPLATE:-}" ]] && mkdir -p "$TEMPLATE_DIR"
    [[ -n "${DO_404:-}" ]] && mkdir -p "$BYP4_DIR"
    [[ -n "${DO_NMAP:-}" ]] && mkdir -p "$NMAP_DIR"
    [[ -n "${DO_SCREENSHOTS:-}" ]] && mkdir -p "$SCREENSHOT_DIR"
    [[ -n "${DO_HTTPX:-}" ]] && mkdir -p "$HTTPX_DIR"
    [[ -n "${DO_WHATWEB:-}" ]] && mkdir -p "$WW_DIR"
    [[ -n "${DO_NUCLEI:-}" ]] && mkdir -p "$NUCLEI_DIR"
    if [[ -n "${DO_FFUF:-}" ]]; then
        mkdir -p "$FFUF_DIR"
        tr ',' '\n' <<<"${FFUF_METHODS:-GET}" | sed '/^[[:space:]]*$/d' >"$METHODS"
    fi
    [[ -n "${DO_VIRTUAL:-}" ]] && mkdir -p "$VIRTUAL_DIR"
    [[ -n "${DO_SUBJS:-}" ]] && mkdir -p "$SUBJS_DIR"
    [[ -n "${DO_TESTSSL:-}" ]] && { mkdir -p "$TESTSSL_DIR"; : >"$TESTSSL_ERRORS"; }
    [[ -n "${DO_SSHAUDIT:-}" ]] && mkdir -p "$SSHAUDIT_DIR"
    [[ -n "${DO_SNMP:-}" ]] && mkdir -p "$SNMP_DIR"
    [[ -n "${DO_NUCLEI_NET:-}" ]] && mkdir -p "$NUCLEI_DIR"

    printf "${QP}working dir -> '${IL}%s${RST}'\n" "$WORK_DIR"
}

function append_json_to_jsonl() {
    local src_json="$1"
    local dst_jsonl="$2"
    local jq_filter="${3:-.}"
    if [[ -s "$src_json" && -n "${JQ:-}" && -x "$JQ" ]]; then
        "$JQ" -c "$jq_filter" "$src_json" >>"$dst_jsonl" 2>/dev/null || true
    fi
}

function write_ffuf_html_report() {
    local src_jsonl="$1"
    local out_html="$2"
    local title="$3"
    local show_host="${4:-false}"

    if [[ ! -s "$src_jsonl" || -z "${JQ:-}" || ! -x "$JQ" ]]; then
        return 0
    fi

    local total_hits
    total_hits="$(count_lines "$src_jsonl")"
    local host_th=""
    [[ "$show_host" == "true" ]] && host_th="<th>Host</th>"

    {
        cat <<EOF
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>${title}</title>
<style>
:root{--bg:#0d1117;--fg:#e6edf3;--muted:#8b949e;--card:#161b22;--border:#30363d;--accent:#58a6ff}
*{box-sizing:border-box}body{margin:0;padding:24px;font:14px/1.5 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;background:var(--bg);color:var(--fg)}
h1{margin:0 0 6px;font-size:20px}.meta{color:var(--muted);margin:0 0 16px;font-size:13px}
.bar{display:flex;gap:8px;flex-wrap:wrap;align-items:center;margin-bottom:14px}
input{flex:1;min-width:220px;padding:8px 10px;border-radius:6px;border:1px solid var(--border);background:var(--card);color:var(--fg)}
.pill{padding:6px 10px;border-radius:6px;border:1px solid var(--border);background:var(--card);color:var(--fg);cursor:pointer;font-size:12px}
.pill.active{border-color:var(--accent);color:var(--accent)}
table{width:100%;border-collapse:collapse;background:var(--card);border:1px solid var(--border);border-radius:8px;overflow:hidden}
th,td{padding:8px 10px;text-align:left;border-bottom:1px solid var(--border);vertical-align:top;word-break:break-word}
th{font-size:12px;text-transform:uppercase;color:var(--muted);background:#1c2128}
a{color:var(--accent);text-decoration:none}a:hover{text-decoration:underline}
.st{display:inline-block;padding:2px 7px;border-radius:4px;font-weight:600;font-size:12px}
.s2{background:#1b4721;color:#7ee787}.s3{background:#132f4c;color:#79c0ff}.s4{background:#4d2d00;color:#f2cc60}.s5{background:#490202;color:#ff7b72}
</style>
</head>
<body>
<h1>${title}</h1>
<p class="meta">Offline report generated by vide.sh &middot; <span id="cnt">${total_hits}</span> / ${total_hits} hits</p>
<div class="bar">
  <input id="q" type="search" placeholder="Filter by URL, status, host, or redirect...">
  <button class="pill active" data-f="">All</button>
  <button class="pill" data-f="2">2xx</button>
  <button class="pill" data-f="3">3xx</button>
  <button class="pill" data-f="4">4xx</button>
  <button class="pill" data-f="5">5xx</button>
</div>
<table>
<thead><tr><th>Status</th><th>Length</th><th>Words</th>${host_th}<th>URL</th><th>Redirect</th></tr></thead>
<tbody id="rows">
EOF
        if [[ "$show_host" == "true" ]]; then
            # shellcheck disable=SC2016
            "$JQ" -r '
                (.status // 0 | tostring) as $st |
                ($st[0:1]) as $cls |
                "<tr data-s=\"\($cls)\"><td><span class=\"st s\($cls)\">\($st | @html)</span></td><td>\(.length // "-" | tostring | @html)</td><td>\(.words // "-" | tostring | @html)</td><td>\(.host // "" | @html)</td><td><a href=\"\(.url // "" | @html)\" target=\"_blank\" rel=\"noopener\">\(.url // "" | @html)</a></td><td>\(.redirectlocation // "" | @html)</td></tr>"
            ' "$src_jsonl" 2>/dev/null || true
        else
            # shellcheck disable=SC2016
            "$JQ" -r '
                (.status // 0 | tostring) as $st |
                ($st[0:1]) as $cls |
                "<tr data-s=\"\($cls)\"><td><span class=\"st s\($cls)\">\($st | @html)</span></td><td>\(.length // "-" | tostring | @html)</td><td>\(.words // "-" | tostring | @html)</td><td><a href=\"\(.url // "" | @html)\" target=\"_blank\" rel=\"noopener\">\(.url // "" | @html)</a></td><td>\(.redirectlocation // "" | @html)</td></tr>"
            ' "$src_jsonl" 2>/dev/null || true
        fi
        cat <<'EOF'
</tbody>
</table>
<script>
const q=document.getElementById('q'),rows=[...document.querySelectorAll('#rows tr')],cnt=document.getElementById('cnt');
let st='';
function apply(){
  const term=q.value.trim().toLowerCase();let n=0;
  for(const r of rows){
    const ok=(!st||r.dataset.s===st)&&(!term||r.textContent.toLowerCase().includes(term));
    r.style.display=ok?'':'none';if(ok)n++;
  }
  cnt.textContent=n;
}
q.addEventListener('input',apply);
document.querySelectorAll('.pill').forEach(b=>b.addEventListener('click',()=>{
  document.querySelectorAll('.pill').forEach(x=>x.classList.remove('active'));
  b.classList.add('active');st=b.dataset.f;apply();
}));
</script>
</body>
</html>
EOF
    } >"$out_html"
}

function write_run_meta() {
    local meta_file="${WORK_DIR}/run_meta.json"
    local finished_iso
    finished_iso="$(date -Iseconds)"

    local -a enabled_mods=()
    [[ -n "${DO_HTTPX:-}" ]] && enabled_mods+=("httpx")
    [[ -n "${DO_CRAWL:-}" ]] && enabled_mods+=("crawl")
    [[ -n "${DO_SCREENSHOTS:-}" ]] && enabled_mods+=("screenshot")
    [[ -n "${DO_WHATWEB:-}" ]] && enabled_mods+=("whatweb")
    [[ -n "${DO_NUCLEI:-}" ]] && enabled_mods+=("nuclei")
    [[ -n "${DO_FFUF:-}" ]] && enabled_mods+=("ffuf")
    [[ -n "${DO_VIRTUAL:-}" ]] && enabled_mods+=("virtual")
    [[ -n "${DO_SUBJS:-}" ]] && enabled_mods+=("subjs")
    [[ -n "${DO_404:-}" ]] && enabled_mods+=("bypass40X")
    [[ -n "${DO_NMAP:-}" ]] && enabled_mods+=("nmap")
    [[ -n "${DO_TESTSSL:-}" ]] && enabled_mods+=("ssl")
    [[ -n "${DO_SSHAUDIT:-}" ]] && enabled_mods+=("ssh")
    [[ -n "${DO_SNMP:-}" ]] && enabled_mods+=("snmp")
    [[ -n "${DO_NUCLEI_NET:-}" ]] && enabled_mods+=("nuclei_net")

    local raw_cnt web_cnt http_cnt https_cnt
    raw_cnt="$(count_lines "$RAW_TARGETS_FILE")"
    web_cnt="$(count_lines "$WEB_TARGETS_FILE")"
    http_cnt="$(count_lines "$HTTP_SERVERS")"
    https_cnt="$(count_lines "$HTTPS_SERVERS")"

    if [[ -n "${JQ:-}" && -x "$JQ" ]]; then
        local mods_json="[]"
        if [[ "${#enabled_mods[@]}" -gt 0 ]]; then
            mods_json="$(printf '%s\n' "${enabled_mods[@]}" | "$JQ" -R . | "$JQ" -s .)"
        fi
        # shellcheck disable=SC2016
        "$JQ" -n \
            --arg version "${VERSION:-2.3}" \
            --arg started_at "${RUN_STARTED_ISO:-}" \
            --arg finished_at "$finished_iso" \
            --arg work_dir "$WORK_DIR" \
            --arg input_mode "${INPUT_MODE:-}" \
            --arg input_source "$( [[ "${INPUT_MODE:-}" == "stdin" ]] && printf 'stdin' || printf '%s' "${INPUT_VALUE:-}" )" \
            --arg proxy "${PROXY:-}" \
            --argjson threads "${THREADS:-40}" \
            --argjson rate_limit "${RATE_LIMIT:-100}" \
            --argjson dry_run "$( [[ "${DRY_RUN:-false}" == "true" ]] && printf 'true' || printf 'false' )" \
            --argjson modules "$mods_json" \
            --argjson raw_targets "$raw_cnt" \
            --argjson web_targets "$web_cnt" \
            --argjson http_servers "$http_cnt" \
            --argjson https_servers "$https_cnt" \
            '{
                version: $version,
                started_at: $started_at,
                finished_at: $finished_at,
                work_dir: $work_dir,
                input: { mode: $input_mode, source: $input_source },
                options: { proxy: $proxy, threads: $threads, rate_limit: $rate_limit, dry_run: $dry_run },
                modules: $modules,
                counts: {
                    raw_targets: $raw_targets,
                    web_targets: $web_targets,
                    http_servers: $http_servers,
                    https_servers: $https_servers
                }
            }' >"$meta_file"
    fi
}

function write_run_summary() {
    local summary_file="${WORK_DIR}/summary.txt"
    local raw_cnt web_cnt http_cnt https_cnt snmp_tgt_cnt
    raw_cnt="$(count_lines "$RAW_TARGETS_FILE")"
    web_cnt="$(count_lines "$WEB_TARGETS_FILE")"
    http_cnt="$(count_lines "$HTTP_SERVERS")"
    https_cnt="$(count_lines "$HTTPS_SERVERS")"
    snmp_tgt_cnt=0
    [[ -f "${SNMP_TARGETS_FILE:-}" ]] && snmp_tgt_cnt="$(count_lines "$SNMP_TARGETS_FILE")"

    local -a lines=()
    lines+=("=== vide.sh Run Summary ===")
    lines+=("Workspace: ${WORK_DIR}")
    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        lines+=("Mode:      dry-run (no external tools executed)")
    fi
    if [[ "$snmp_tgt_cnt" -gt 0 ]]; then
        lines+=("Targets:   ${raw_cnt} TCP, ${snmp_tgt_cnt} SNMP (udp/161)")
    else
        lines+=("Targets:   ${raw_cnt}")
    fi

    if has_web_modules || ! has_net_modules; then
        lines+=("Web live:  ${web_cnt} (${http_cnt} http / ${https_cnt} https)")
    fi

    if [[ -n "${DO_SCREENSHOTS:-}" ]]; then
        local ss_cnt=0
        if [[ -f "${SCREENSHOT_DIR}/gowitness.jsonl" ]]; then
            ss_cnt="$(count_lines "${SCREENSHOT_DIR}/gowitness.jsonl")"
        elif [[ -d "$SCREENSHOT_DIR" ]]; then
            ss_cnt="$(find "$SCREENSHOT_DIR" -maxdepth 1 -type f \( -name '*.jpeg' -o -name '*.jpg' -o -name '*.png' \) | wc -l | tr -d '[:space:]')"
        fi
        lines+=("Screens:   ${ss_cnt} captured (screenshots/)")
    fi

    if [[ -n "${DO_WHATWEB:-}" ]]; then
        local ww_cnt
        ww_cnt="$(count_lines "${WW_DIR}/all.jsonl")"
        lines+=("WhatWeb:   ${ww_cnt} records (whatweb/brief_all.log)")
    fi

    if [[ -n "${DO_FFUF:-}" ]]; then
        local ffuf_cnt ffuf_note="ffuf/hits.txt"
        ffuf_cnt="$(count_lines "${FFUF_DIR}/all.jsonl")"
        [[ -s "${FFUF_DIR}/report.html" ]] && ffuf_note="ffuf/hits.txt, ffuf/report.html"
        lines+=("ffuf hits: ${ffuf_cnt} (${ffuf_note})")
    fi

    if [[ -n "${DO_VIRTUAL:-}" ]]; then
        local vhost_cnt vhost_note="virtual/hits.txt"
        vhost_cnt="$(count_lines "${VIRTUAL_DIR}/all.jsonl")"
        [[ -s "${VIRTUAL_DIR}/report.html" ]] && vhost_note="virtual/hits.txt, virtual/report.html"
        lines+=("Vhosts:    ${vhost_cnt} hits (${vhost_note})")
    fi

    if [[ -n "${DO_NUCLEI:-}" ]]; then
        local nuc_cnt nuc_sev=""
        nuc_cnt="$(count_lines "${NUCLEI_DIR}/findings.jsonl")"
        if [[ "$nuc_cnt" -gt 0 && -n "${JQ:-}" && -x "$JQ" ]]; then
            # shellcheck disable=SC2016
            nuc_sev="$("$JQ" -rs '[.[].info.severity // empty] | group_by(.) | map("\(.[0]):\(length)") | join(", ")' "${NUCLEI_DIR}/findings.jsonl" 2>/dev/null || true)"
        fi
        if [[ -n "$nuc_sev" ]]; then
            lines+=("Nuclei:    ${nuc_cnt} web findings (${nuc_sev}) (nuclei/findings.txt)")
        else
            lines+=("Nuclei:    ${nuc_cnt} web findings (nuclei/findings.txt)")
        fi
    fi

    if [[ -n "${DO_NUCLEI_NET:-}" ]]; then
        local nnet_cnt
        nnet_cnt="$(count_lines "${NUCLEI_DIR}/net_findings.jsonl")"
        lines+=("NucleiNet: ${nnet_cnt} infra findings (nuclei/net_findings.txt)")
    fi

    if [[ -n "${DO_SSHAUDIT:-}" ]]; then
        local ssh_cnt pol_total pol_fail=0
        ssh_cnt="$(count_lines "${SSHAUDIT_DIR}/all.jsonl")"
        pol_total="$(count_lines "${SSHAUDIT_DIR}/policy_all.jsonl")"
        if [[ "$pol_total" -gt 0 && -n "${JQ:-}" && -x "$JQ" ]]; then
            pol_fail="$("$JQ" -s '[.[] | select(.passed == false)] | length' "${SSHAUDIT_DIR}/policy_all.jsonl" 2>/dev/null || printf '0')"
        fi
        if [[ "$pol_total" -gt 0 ]]; then
            lines+=("SSH audit: ${ssh_cnt} hosts (${pol_fail}/${pol_total} policy failed) (ssh-audit/)")
        else
            lines+=("SSH audit: ${ssh_cnt} hosts (ssh-audit/)")
        fi
    fi

    if [[ -n "${DO_TESTSSL:-}" ]]; then
        local tls_cnt=0
        if [[ -d "$TESTSSL_DIR" ]]; then
            tls_cnt="$(find "$TESTSSL_DIR" -maxdepth 1 -type f -name '*.json' | wc -l | tr -d '[:space:]')"
        fi
        lines+=("TLS audit: ${tls_cnt} JSON reports (testssl/)")
    fi

    if [[ -n "${DO_SNMP:-}" ]]; then
        local snmp_cnt
        snmp_cnt="$(count_lines "${SNMP_DIR}/all.jsonl")"
        lines+=("SNMP hits: ${snmp_cnt} hosts walked (snmp/all.jsonl)")
    fi

    printf '%s\n' "${lines[@]}" >"$summary_file"
    printf '\n'
    printf '%s\n' "${lines[@]}"
    printf '%bsummary saved -> '\''%b%s%b'\''\n' "$OP" "$IL" "$summary_file" "$RST"
}

function display_help() {
    # shellcheck disable=SC2059
    printf "\
${IN}Usage:${RST} vide.sh [input] [mods] [options] [misc]

${IN}Input:${RST}
    input                      Nmap .xml file or directory, target list file,
                               single target string, or piped via stdin

${IN}Pipeline Mods:${RST}
    -sp                        Skip probing with ${UL}httpx${RST}
    -sc                        Skip crawling with ${UL}katana${RST}
    --http-only                Only pass HTTP targets from httpx to web modules
    --https-only               Only pass HTTPS targets from httpx to web modules

${IN}Web Modules:${RST}
    -es                        Enable ${UL}gowitness${RST} screenshots (SQLite + JSONL)
    -ew                        Enable ${UL}whatweb${RST} scans (text + JSONL)
    -eu                        Enable ${UL}nuclei${RST} scans (text + JSONL w/ req/resp)
    -ef                        Enable ${UL}ffuf${RST} directory brute forcing (JSON + JSONL)
    -ev                        Enable ${UL}ffuf${RST} virtual host fuzzing (JSON + JSONL)
    -ej                        Enable ${UL}katana + subjs${RST} JS crawl
    -eb                        Enable ${UL}byp4xx${RST} 40X bypass scans
    --all                      Enable all web modules above

${IN}Network / Service Modules:${RST}
    -en                        Enable ${UL}nmap${RST} NSE script scans (opt-in)
    -el                        Enable ${UL}testssl.sh${RST} scans (opt-in; log + JSON + JSONL)
    -eh                        Enable ${UL}ssh-audit${RST} scans w/ BSI TR-02102-4 policy (opt-in; txt + JSON + JSONL)
    -eg|--snmp                 Enable ${UL}SNMP${RST} community + sys/route triage (onesixtyone + snmpwalk; txt + JSONL)
    -eN|--net-nuclei           Enable ${UL}nuclei${RST} network/infra pass on non-HTTP TCP targets (txt + JSONL)
    --force                    Run nmap NSE even when XML service confidence <= 3
    --ssh-policy <path|name>   Override ssh-audit policy file/name (or 'none' to disable)

${IN}Overrides & Misc:${RST}
    -h|--help                  Show this message
    -c|--config <file>         Config file to load (default: config.sh)
    -o|--out-dir <path>        Base output directory (default: \$PWD/vide_runs)
    --proxy <url>              HTTP/SOCKS proxy URL for web tools (e.g. http://127.0.0.1:8080)
    --threads <n>              Override thread count
    --rate-limit <n>           Override rate limit
    --header <hdr>             Custom HTTP header (e.g. 'Authorization: Bearer ...')
    --wordlist <file>          Override ffuf directory wordlist
    --prefer-ip                Prefer IP addresses over PTR hostnames from Nmap XML
    --vhost-domain <domain>    Base domain for virtual host fuzzing (Host: FUZZ.<domain>)
    --ffuf-html                Generate merged offline HTML reports (ffuf/report.html & virtual/report.html)
    --dry-run                  Log and print commands without executing them
    --no-banner                Suppress ASCII banner
    --verify                   Check binaries, config, and default assets

${IN}Examples:${RST}
    ${IL}# skip crawl and probing, run virtual host scan on a list of targets${RST}
    vide.sh scope.txt -sp -sc -ev
    ${IL}# run nuclei and whatweb on an nmap XML directory or single .xml file${RST}
    vide.sh nmap/ -sc -eu -ew
    vide.sh scan.xml -sc -eu -en -eh
    ${IL}# pipe targets via stdin with flags and proxy${RST}
    echo example.com | vide.sh -sp -es --proxy http://127.0.0.1:8080
    ${IL}# ssl and ssh-audit (with default BSI TR-02102-4 policy) on a target${RST}
    vide.sh '10.0.13.37:8443' -el
    vide.sh '10.0.13.37:22' -eh
    ${IL}# verify current configuration and discovered tools${RST}
    vide.sh --verify\n"
}

function cleanUp() {
    if [[ -n "${TMP_DIR:-}" && -d "$TMP_DIR" ]]; then
        rm -rf "$TMP_DIR"
    fi
}

function error() {
    printf "${EP}Error: %s\n\n" "$1" >&2
    display_help >&2
    exit 1
}

function print_banner() {
    local vs="${BD}${GN}${VERSION}${RST}"
    printf "\
        _______________
    ${BD}==c(___(o(______(_()${RST}
              \\=\\
               )=\\    ┌───────────────────────────${IN}~vide~${RST}──┐
              //|\\\\   │ attack surface enumeration        │
             //|| \\\\  │ version: %s                      │
            // ||. \\\\ └──────────────────${IL}@dreizehnutters${RST}──┘
          .//  ||   \\\\ .
          //  .      \\\\ \n\n" "$vs"
}

function sanitize_filename() {
    local raw="$1"
    local clean
    clean="$(printf '%s' "$raw" | tr -cs 'A-Za-z0-9._-' '_')"
    clean="${clean#_}"
    clean="${clean%_}"
    printf '%s' "${clean:-target}"
}

function strip_brackets() {
    local h="$1"
    h="${h#[}"
    h="${h%]}"
    printf '%s' "$h"
}

function is_ipv6() {
    local h
    h="$(strip_brackets "$1")"
    [[ "$h" == *:*:* ]]
}

function is_ip_literal() {
    local h
    h="$(strip_brackets "$1")"
    if [[ "$h" == *:*:* ]]; then
        return 0
    fi
    [[ "$h" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]
}

function format_host_port() {
    local h p
    h="$(strip_brackets "$1")"
    p="$2"
    if [[ "$h" == *:*:* ]]; then
        printf '[%s]:%s' "$h" "$p"
    else
        printf '%s:%s' "$h" "$p"
    fi
}

function lookup_host_ip() {
    local h="$1"
    if [[ -n "${HOST_IP_MAP_FILE:-}" && -s "${HOST_IP_MAP_FILE:-}" ]]; then
        awk -F'\t' -v target="$h" '$1 == target { print $2; exit }' "$HOST_IP_MAP_FILE"
    fi
}

function parse() {
    local input="$1"
    unset DO_SSL
    PROTO="http"
    PORT=0
    URL_PATH=""
    IP=""

    local rest="$input"
    if [[ "$rest" == *'://'* ]]; then
        PROTO="${rest%%://*}"
        rest="${rest#*://}"
    fi

    # Split path/query from authority
    if [[ "$rest" == */* ]]; then
        URL_PATH="/${rest#*/}"
        rest="${rest%%/*}"
    fi

    # Handle bracketed IPv6 [addr]:port or [addr], or bare IPv6 without port
    if [[ "$rest" == \[*\]* ]]; then
        IP="${rest%%]*}]"
        local after_bracket="${rest#*]}"
        if [[ "$after_bracket" == :* ]]; then
            PORT="${after_bracket#:}"
        fi
    elif [[ "$rest" == *:*:* ]]; then
        IP="[${rest}]"
        PORT=0
    elif [[ "$rest" == *:* ]]; then
        IP="${rest%%:*}"
        PORT="${rest#*:}"
    else
        IP="$rest"
    fi

    # Strip any non-numeric trailing junk from PORT if present
    if [[ -n "$PORT" && ! "$PORT" =~ ^[0-9]+$ ]]; then
        PORT=0
    fi

    if [[ "$PROTO" == https* ]]; then
        DO_SSL="true"
        [[ "$PORT" -eq 0 ]] && PORT=443
    elif [[ "$input" == *'://'* && "$PORT" -eq 0 ]]; then
        PORT=80
    fi

    # Build clean BASE_URL (scheme://host[:port])
    if [[ "$PORT" -gt 0 ]] && ! { [[ "$PROTO" == "http" && "$PORT" -eq 80 ]] || [[ "$PROTO" == "https" && "$PORT" -eq 443 ]]; }; then
        BASE_URL="${PROTO}://${IP}:${PORT}"
    else
        BASE_URL="${PROTO}://${IP}"
    fi

    local slug="${PROTO}_${IP}_${PORT}"
    if [[ -n "$URL_PATH" && "$URL_PATH" != "/" ]]; then
        slug="${slug}_${URL_PATH}"
    fi
    FILE_NAME="$(sanitize_filename "$slug")"
    REPLY=("$PROTO" "$IP" "$PORT" "$FILE_NAME" "${DO_SSL:-}")
}

function dissect() {
    local input="$1"
    PROTO_L4="tcp"
    TUNNEL=""
    if [[ "$input" == *'#'* ]]; then
        IFS='#' read -r IP PORT CONF SVC PROTO_L4 TUNNEL <<<"$input"
        [[ -z "$CONF" || ! "$CONF" =~ ^[0-9]+$ ]] && CONF=0
        [[ -z "$SVC" ]] && SVC="?"
        [[ -z "$PROTO_L4" ]] && PROTO_L4="tcp"
        REPLY=("$IP" "$PORT" "$CONF" "$SVC")
    else
        CONF=10
        parse "$input"
        SVC="???"
        REPLY=("$IP" "$PORT" "$CONF" "$SVC")
    fi
}

function l2() {
    printf "\t${YL}[%s/%s] ${RST}${BD}%s${RST} %s\n" "$COUNTER" "${NUM_WS:-0}" "${1:-}" "${TARGET:-}"
}

function detect_starttls_proto() {
    local port="$1"
    local svc="${2:-}"
    local tunnel="${3:-}"
    # Implicit/direct TLS never uses --starttls
    if [[ "$tunnel" == "ssl" ]]; then
        return 0
    fi
    case "${svc,,}" in
        https*|smtps*|imaps*|pop3s*|ldaps*|ftps*|sips*|*ssl*|*tls*)
            return 0
            ;;
        smtp*|submission*) printf 'smtp'; return 0 ;;
        pop3*)             printf 'pop3'; return 0 ;;
        imap*)             printf 'imap'; return 0 ;;
        ftp*)              printf 'ftp'; return 0 ;;
        ldap*)             printf 'ldap'; return 0 ;;
        postgres*)         printf 'postgres'; return 0 ;;
        mysql*)            printf 'mysql'; return 0 ;;
        xmpp-server*)      printf 'xmpp-server'; return 0 ;;
        xmpp*)             printf 'xmpp'; return 0 ;;
        nntp*)             printf 'nntp'; return 0 ;;
        lmtp*)             printf 'lmtp'; return 0 ;;
        sieve*)            printf 'sieve'; return 0 ;;
        irc*)              printf 'irc'; return 0 ;;
    esac
    case "$port" in
        21)      printf 'ftp' ;;
        24)      printf 'lmtp' ;;
        25|587)  printf 'smtp' ;;
        110)     printf 'pop3' ;;
        119)     printf 'nntp' ;;
        143)     printf 'imap' ;;
        389)     printf 'ldap' ;;
        3306)    printf 'mysql' ;;
        4190)    printf 'sieve' ;;
        5222)    printf 'xmpp' ;;
        5269)    printf 'xmpp-server' ;;
        5432)    printf 'postgres' ;;
    esac
}

function is_tls_service() {
    local port="$1"
    local svc="$2"
    local tunnel="$3"
    if [[ "$tunnel" == "ssl" ]]; then
        return 0
    fi
    case "${svc,,}" in
        https*|*ssl*|*tls*|smtp*|imap*|pop3*|ldap*|ftp*|postgresql*|ms-wbt-server*|xmpp*|vnc*|sips*)
            return 0
            ;;
    esac
    case "$port" in
        443|465|587|636|990|993|995|3389|5432|8443)
            return 0
            ;;
    esac
    return 1
}

function is_ssh_service() {
    local port="$1"
    local svc="$2"
    if [[ "${svc,,}" == *ssh* || "$port" == "22" ]]; then
        return 0
    fi
    return 1
}

function is_snmp_service() {
    local port="$1"
    local svc="$2"
    local proto="$3"
    [[ "$proto" == "udp" && ( "$port" == "161" || "${svc,,}" == *snmp* ) ]]
}

function parse_nmap_xml_files() {
    local -a xml_files=("$@")
    if ! require_bin "$XMLS" "xmlstarlet"; then
        exit 1
    fi
    local raw_parsed="${TMP_DIR}/nmap_raw.txt"
    local dedup_parsed="${TMP_DIR}/nmap_dedup.txt"

    if [[ "${PREFER_IP:-false}" == "true" ]]; then
        if ! "$XMLS" sel -t -m '//port/state[@state="open"]/parent::port' \
            --if 'ancestor::host/address[@addrtype="ipv4"]/@addr' \
                -v '(ancestor::host/address[@addrtype="ipv4"]/@addr)[1]' \
            --elif 'ancestor::host/address[@addrtype="ipv6"]/@addr' \
                -v '(ancestor::host/address[@addrtype="ipv6"]/@addr)[1]' \
            --else \
                -v '(ancestor::host/address/@addr)[1]' \
            --break \
            -o '#' -v './@portid' -o '#' -v './service/@conf' -o '#' -v './service/@name' \
            -o '#' -v './@protocol' -o '#' -v './service/@tunnel' -o '#' \
            --if 'ancestor::host/address[@addrtype="ipv4"]/@addr' \
                -v '(ancestor::host/address[@addrtype="ipv4"]/@addr)[1]' \
            --elif 'ancestor::host/address[@addrtype="ipv6"]/@addr' \
                -v '(ancestor::host/address[@addrtype="ipv6"]/@addr)[1]' \
            --else \
                -v '(ancestor::host/address/@addr)[1]' \
            --break \
            -n "${xml_files[@]}" >"$raw_parsed"; then
            error "xmlstarlet failed while parsing nmap XML input"
        fi
    else
        if ! "$XMLS" sel -t -m '//port/state[@state="open"]/parent::port' \
            --if 'ancestor::host/hostnames/hostname[@type="PTR"]/@name' \
                -v '(ancestor::host/hostnames/hostname[@type="PTR"]/@name)[1]' \
            --elif 'ancestor::host/address[@addrtype="ipv4"]/@addr' \
                -v '(ancestor::host/address[@addrtype="ipv4"]/@addr)[1]' \
            --elif 'ancestor::host/address[@addrtype="ipv6"]/@addr' \
                -v '(ancestor::host/address[@addrtype="ipv6"]/@addr)[1]' \
            --else \
                -v '(ancestor::host/address/@addr)[1]' \
            --break \
            -o '#' -v './@portid' -o '#' -v './service/@conf' -o '#' -v './service/@name' \
            -o '#' -v './@protocol' -o '#' -v './service/@tunnel' -o '#' \
            --if 'ancestor::host/address[@addrtype="ipv4"]/@addr' \
                -v '(ancestor::host/address[@addrtype="ipv4"]/@addr)[1]' \
            --elif 'ancestor::host/address[@addrtype="ipv6"]/@addr' \
                -v '(ancestor::host/address[@addrtype="ipv6"]/@addr)[1]' \
            --else \
                -v '(ancestor::host/address/@addr)[1]' \
            --break \
            -n "${xml_files[@]}" >"$raw_parsed"; then
            error "xmlstarlet failed while parsing nmap XML input"
        fi
    fi

    grep '#' "$raw_parsed" | sort -u -V \
        | sort -t'#' -k3,3rn \
        | awk -F'#' '!a[$1,$2,$5]++' \
        | sort -V >"$dedup_parsed" || true

    : >"$NMAP_META_FILE"
    : >"$RAW_TARGETS_FILE"
    : >"$HOST_IP_MAP_FILE"
    : >"$TLS_TARGETS_FILE"
    : >"$SSH_TARGETS_FILE"
    : >"$SNMP_TARGETS_FILE"

    local line host port conf svc proto tunnel addr hp st_proto
    while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        IFS='#' read -r host port conf svc proto tunnel addr <<<"$line"
        [[ -z "$host" || -z "$port" ]] && continue
        [[ -z "$proto" ]] && proto="tcp"

        if [[ -n "$addr" && "$host" != "$addr" ]]; then
            printf '%s\t%s\n' "$host" "$addr" >>"$HOST_IP_MAP_FILE"
        fi

        printf '%s#%s#%s#%s#%s#%s\n' "$host" "$port" "$conf" "$svc" "$proto" "$tunnel" >>"$NMAP_META_FILE"

        # Exclude UDP ports from TCP/HTTP target lists (UDP stays in NMAP_META_FILE / SNMP_TARGETS_FILE)
        if [[ "$proto" == "tcp" ]]; then
            hp="$(format_host_port "$host" "$port")"
            printf '%s\n' "$hp" >>"$RAW_TARGETS_FILE"
            if is_tls_service "$port" "$svc" "$tunnel"; then
                st_proto="$(detect_starttls_proto "$port" "$svc" "$tunnel")"
                if [[ -n "$st_proto" ]]; then
                    printf -- '--starttls %s %s\n' "$st_proto" "$hp" >>"$TLS_TARGETS_FILE"
                else
                    printf '%s\n' "$hp" >>"$TLS_TARGETS_FILE"
                fi
            fi
            if is_ssh_service "$port" "$svc"; then
                printf '%s\n' "$hp" >>"$SSH_TARGETS_FILE"
            fi
        elif is_snmp_service "$port" "$svc" "$proto"; then
            hp="$(format_host_port "$host" "$port")"
            printf '%s\n' "$hp" >>"$SNMP_TARGETS_FILE"
        fi
    done <"$dedup_parsed"

    sort -u -V -o "$RAW_TARGETS_FILE" "$RAW_TARGETS_FILE"
    sort -u -o "$HOST_IP_MAP_FILE" "$HOST_IP_MAP_FILE"
    sort -u -V -o "$TLS_TARGETS_FILE" "$TLS_TARGETS_FILE"
    sort -u -V -o "$SSH_TARGETS_FILE" "$SSH_TARGETS_FILE"
    sort -u -V -o "$SNMP_TARGETS_FILE" "$SNMP_TARGETS_FILE"
}

function ingest_input() {
    local input_mode="$1"
    local input_value="$2"

    : >"$RAW_TARGETS_FILE"
    : >"$NMAP_META_FILE"

    case "$input_mode" in
        xml_dir)
            local -a xml_files=()
            local f
            while IFS= read -r -d '' f; do
                xml_files+=("$f")
            done < <(find "$input_value" -maxdepth 1 -type f -name '*.xml' -print0)
            if [[ "${#xml_files[@]}" -eq 0 ]]; then
                printf "${EP}no '.xml' files found in '%s'\n" "$input_value" >&2
                exit 1
            fi
            printf "${OP}grepping open ports per host from '%s/*.xml'${RST}\n" "$input_value"
            parse_nmap_xml_files "${xml_files[@]}"
            HAS_NMAP_META="true"
            ;;
        xml_file)
            printf "${OP}grepping open ports per host from '%s'${RST}\n" "$input_value"
            parse_nmap_xml_files "$input_value"
            HAS_NMAP_META="true"
            ;;
        list_file)
            grep -v '^[[:space:]]*#' "$input_value" | sed '/^[[:space:]]*$/d' | sort -u -V >"$RAW_TARGETS_FILE" || true
            ;;
        direct)
            printf '%s\n' "$input_value" | sed '/^[[:space:]]*$/d' >"$RAW_TARGETS_FILE"
            ;;
        stdin)
            grep -v '^[[:space:]]*#' <<<"$input_value" | sed '/^[[:space:]]*$/d' | sort -u -V >"$RAW_TARGETS_FILE" || true
            ;;
        *)
            error "No valid input provided."
            ;;
    esac
}

function has_web_modules() {
    [[ -n "${DO_SCREENSHOTS:-}" || -n "${DO_WHATWEB:-}" \
        || -n "${DO_NUCLEI:-}" || -n "${DO_FFUF:-}" \
        || -n "${DO_VIRTUAL:-}" || -n "${DO_SUBJS:-}" || -n "${DO_404:-}" ]]
}

function has_net_modules() {
    [[ -n "${DO_NMAP:-}" || -n "${DO_TESTSSL:-}" || -n "${DO_SSHAUDIT:-}" || -n "${DO_SNMP:-}" || -n "${DO_NUCLEI_NET:-}" ]]
}

function count_lines() {
    local file="$1"
    if [[ -f "$file" ]]; then
        wc -l <"$file" | tr -d '[:space:]'
    else
        printf '0'
    fi
}

function run_module() {
    local mod_file="$1"
    SKIP_MODULE="false"
    COUNTER=1
    # shellcheck source=/dev/null
    source "${MODULE_PATH}/${mod_file}"
    SKIP_MODULE="false"
    COUNTER=1
}

function exec_modules() {
    local web_count net_count
    web_count="$(count_lines "$WEB_TARGETS_FILE")"
    net_count="$(count_lines "$RAW_TARGETS_FILE")"

    if has_web_modules; then
        if [[ "$web_count" -eq 0 ]]; then
            printf '%bno web targets to work on\n' "$EP"
        else
            TARGETS_FILE="$WEB_TARGETS_FILE"
            NUM_WS="$web_count"
            printf "${OP}working on ${LI}%s${RST} web targets${RST}\n" "$NUM_WS"
            [[ -n "${DO_SCREENSHOTS:-}" ]] && run_module "screenshot.sh"
            [[ -n "${DO_WHATWEB:-}" ]] && run_module "whatweb.sh"
            [[ -n "${DO_NUCLEI:-}" ]] && run_module "nuclei.sh"
            [[ -n "${DO_FFUF:-}" ]] && run_module "ffuf.sh"
            [[ -n "${DO_VIRTUAL:-}" ]] && run_module "virtual.sh"
            [[ -n "${DO_SUBJS:-}" ]] && run_module "katana.sh"
            [[ -n "${DO_404:-}" ]] && run_module "bypass40X.sh"
        fi
    fi

    if has_net_modules; then
        local snmp_count=0
        [[ -f "${SNMP_TARGETS_FILE:-}" ]] && snmp_count="$(count_lines "$SNMP_TARGETS_FILE")"
        if [[ "$net_count" -eq 0 && "$snmp_count" -eq 0 ]]; then
            printf '%bno network targets to work on\n' "$EP"
        else
            printf "${OP}working on ${LI}%s${RST} network targets${RST}\n" "$(( net_count + snmp_count ))"
            if [[ -n "${DO_NMAP:-}" ]]; then
                if [[ "${HAS_NMAP_META:-false}" == "true" ]]; then
                    TARGETS_FILE="$NMAP_META_FILE"
                else
                    TARGETS_FILE="$RAW_TARGETS_FILE"
                fi
                NUM_WS="$(count_lines "$TARGETS_FILE")"
                run_module "nmap.sh"
            fi
            if [[ -n "${DO_TESTSSL:-}" ]]; then
                if [[ "${HAS_NMAP_META:-false}" == "true" && -z "${FORCE_EXEC:-}" && -f "${TLS_TARGETS_FILE:-}" ]]; then
                    TARGETS_FILE="$TLS_TARGETS_FILE"
                    NUM_WS="$(count_lines "$TARGETS_FILE")"
                    if [[ "$NUM_WS" -eq 0 ]]; then
                        printf '%bno TLS/STARTTLS targets found in XML metadata (use --force to scan all)\n' "$QP"
                    else
                        run_module "ssl.sh"
                    fi
                else
                    TARGETS_FILE="$RAW_TARGETS_FILE"
                    NUM_WS="$net_count"
                    run_module "ssl.sh"
                fi
            fi
            if [[ -n "${DO_SSHAUDIT:-}" ]]; then
                if [[ "${HAS_NMAP_META:-false}" == "true" && -z "${FORCE_EXEC:-}" && -f "${SSH_TARGETS_FILE:-}" ]]; then
                    TARGETS_FILE="$SSH_TARGETS_FILE"
                    NUM_WS="$(count_lines "$TARGETS_FILE")"
                    if [[ "$NUM_WS" -eq 0 ]]; then
                        printf '%bno SSH targets found in XML metadata (use --force to scan all)\n' "$QP"
                    else
                        run_module "ssh.sh"
                    fi
                else
                    TARGETS_FILE="$RAW_TARGETS_FILE"
                    NUM_WS="$net_count"
                    run_module "ssh.sh"
                fi
            fi
            if [[ -n "${DO_SNMP:-}" ]]; then
                run_module "snmp.sh"
            fi
            if [[ -n "${DO_NUCLEI_NET:-}" ]]; then
                run_module "nuclei_net.sh"
            fi
        fi
    fi

    write_run_meta
    write_run_summary
    printf '%benjoy%b\n' "$MP" "$RST"
}

function run_modules() {
    if [[ -f "$WEB_TARGETS_FILE" ]]; then
        sort -u -V -o "$WEB_TARGETS_FILE" "$WEB_TARGETS_FILE"
    fi
    if [[ -f "$RAW_TARGETS_FILE" ]]; then
        sort -u -V -o "$RAW_TARGETS_FILE" "$RAW_TARGETS_FILE"
    fi
    exec_modules
}
