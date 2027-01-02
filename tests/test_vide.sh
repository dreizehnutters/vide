#!/usr/bin/env bash
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "$(realpath "$0")")/.." && pwd)"
TEST_TMP="$(mktemp -d)"
trap 'rm -rf "$TEST_TMP"' EXIT

PASS=0
FAIL=0

pass() {
    printf '[PASS] %s\n' "$1"
    ((PASS++))
}

fail() {
    printf '[FAIL] %s\n' "$1" >&2
    ((FAIL++))
}

assert_eq() {
    local desc="$1" expected="$2" actual="$3"
    if [[ "$expected" == "$actual" ]]; then
        pass "$desc"
    else
        fail "$desc (expected='$expected', actual='$actual')"
    fi
}

assert_contains() {
    local desc="$1" haystack="$2" needle="$3"
    if grep -Fq -- "$needle" <<<"$haystack"; then
        pass "$desc"
    else
        fail "$desc (missing: $needle)"
    fi
}

assert_not_contains() {
    local desc="$1" haystack="$2" needle="$3"
    if grep -Fq -- "$needle" <<<"$haystack"; then
        fail "$desc (unexpected: $needle)"
    else
        pass "$desc"
    fi
}

assert_file_contains() {
    local desc="$1" file="$2" needle="$3"
    if [[ -f "$file" ]] && grep -Fq -- "$needle" "$file"; then
        pass "$desc"
    else
        fail "$desc (file='$file' missing '$needle')"
    fi
}

# ---= 1. Syntax & ShellCheck =---
if bash -n "${REPO_ROOT}/vide.sh" "${REPO_ROOT}/config.sh" "${REPO_ROOT}/utils.sh" \
    "${REPO_ROOT}/colors.sh" "${REPO_ROOT}"/modules/*.sh; then
    pass "bash -n passes on all scripts"
else
    fail "bash -n failed"
fi

if command -v shellcheck >/dev/null 2>&1; then
    if shellcheck -s bash "${REPO_ROOT}/vide.sh" "${REPO_ROOT}/config.sh" "${REPO_ROOT}/utils.sh" \
        "${REPO_ROOT}/colors.sh" "${REPO_ROOT}"/modules/*.sh; then
        pass "shellcheck passes on all scripts"
    else
        fail "shellcheck reported issues"
    fi
fi

# Verify purged modules are gone
if [[ ! -f "${REPO_ROOT}/modules/webanalyze.sh" && ! -f "${REPO_ROOT}/modules/nikto.sh" ]]; then
    pass "webanalyze.sh and nikto.sh are purged"
else
    fail "webanalyze.sh or nikto.sh still exists"
fi

# ---= 2. BSI TR-02102-4 Policy File Format Check =---
POL_FILE="${REPO_ROOT}/misc/bsi-tr-02102-4.pol"
assert_file_contains "BSI policy has name" "$POL_FILE" 'name = "BSI TR-02102-4 (SSH)"'
assert_file_contains "BSI policy has version = 1" "$POL_FILE" 'version = 1'
assert_file_contains "BSI policy enables subset/reordering" "$POL_FILE" 'allow_algorithm_subset_and_reordering = true'
assert_file_contains "BSI policy enables larger keys" "$POL_FILE" 'allow_larger_keys = true'
assert_file_contains "BSI policy uses ssh-audit 'key exchanges' key" "$POL_FILE" 'key exchanges ='
assert_file_contains "BSI policy enforces >=3072 RSA hostkey size" "$POL_FILE" 'host_key_sizes = {"rsa-sha2-256": {"hostkey_size": 3072}'
assert_file_contains "BSI policy enforces >=3072 DH modulus size" "$POL_FILE" 'dh_modulus_sizes = {"diffie-hellman-group-exchange-sha256": 3072}'

# ---= 3. Unit Tests for parse() and dissect() =---
if (
    # shellcheck disable=SC2034
    SCRIPTPATH="$REPO_ROOT"
    # shellcheck source=/dev/null
    source "${REPO_ROOT}/colors.sh"
    # shellcheck source=/dev/null
    source "${REPO_ROOT}/utils.sh"

    parse "https://10.0.13.37:8443/admin?x=1"
    [[ "$PROTO" == "https" && "$IP" == "10.0.13.37" && "$PORT" == "8443" && "$DO_SSL" == "true" && "$BASE_URL" == "https://10.0.13.37:8443" ]] || exit 10

    parse "https://example.com"
    [[ "$PROTO" == "https" && "$IP" == "example.com" && "$PORT" == "443" && "$DO_SSL" == "true" && "$BASE_URL" == "https://example.com" ]] || exit 11

    parse "http://example.com/app1"
    f1="$FILE_NAME"
    parse "http://example.com/app2"
    f2="$FILE_NAME"
    [[ "$f1" != "$f2" ]] || exit 12

    parse "example.com/login"
    [[ "$PROTO" == "http" && "$IP" == "example.com" && "$PORT" == "0" && "$URL_PATH" == "/login" ]] || exit 13

    parse "10.0.13.37:8443"
    [[ "$PROTO" == "http" && "$IP" == "10.0.13.37" && "$PORT" == "8443" ]] || exit 14

    parse "https://[::1]:8443/api"
    [[ "$PROTO" == "https" && "$IP" == "[::1]" && "$PORT" == "8443" && "$DO_SSL" == "true" ]] || exit 15

    dissect "10.0.0.5#22#10#ssh"
    [[ "$IP" == "10.0.0.5" && "$PORT" == "22" && "$CONF" == "10" && "$SVC" == "ssh" ]] || exit 16

    dissect "10.0.0.5#8080#2#http"
    [[ "$IP" == "10.0.0.5" && "$PORT" == "8080" && "$CONF" == "2" && "$SVC" == "http" ]] || exit 17
); then
    pass "parse() and dissect() unit tests"
else
    fail "parse()/dissect() unit test failed (rc=$?)"
fi

# ---= 4. Create Stub Binaries & Test Config =---
STUB_DIR="${TEST_TMP}/stubs"
TRACE_LOG="${TEST_TMP}/trace.log"
mkdir -p "$STUB_DIR"

make_stub() {
    local name="$1"
    {
        printf '#!/usr/bin/env bash\n'
        printf 'printf '\''%%s %%s\\n'\'' %q "$*" >>%q\n' "$name" "$TRACE_LOG"
        cat
    } >"${STUB_DIR}/${name}"
    chmod +x "${STUB_DIR}/${name}"
}

make_stub httpx <<'STUB'
out=""
while [[ $# -gt 0 ]]; do
    [[ "$1" == "-o" ]] && { out="$2"; shift; }
    shift
done
if [[ -n "$out" ]]; then
    cat >"$out" <<'DATA'
{"url":"http://10.0.0.1:80","status_code":200,"title":"Intranet","tech":["Nginx"],"failed":false}
{"url":"https://10.0.0.1:8443","status_code":200,"title":"Admin","tech":["Apache"],"failed":false}
{"url":"http://10.0.0.1:9999","failed":true}
DATA
fi
STUB

make_stub katana <<'STUB'
out=""
u=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        -o) out="$2"; shift ;;
        -u) u="$2"; shift ;;
    esac
    shift
done
if [[ -n "$out" ]]; then
    printf "%s/app1\n%s/app2\n" "$u" "$u" >"$out"
else
    printf "%s/main.js\n" "$u"
fi
STUB

make_stub gowitness <<'STUB'
true
STUB

make_stub whatweb <<'STUB'
while [[ $# -gt 0 ]]; do
    case "$1" in
        --log-verbose=*) echo "deep" >"${1#--log-verbose=}" ;;
        --log-brief=*) echo "brief" >"${1#--log-brief=}" ;;
        --log-json=*) echo '[{"target":"http://10.0.0.1:80","http_status":200}]' >"${1#--log-json=}" ;;
    esac
    shift
done
STUB

make_stub nuclei <<'STUB'
out=""
jle=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        -o) out="$2"; shift ;;
        -jle) jle="$2"; shift ;;
    esac
    shift
done
[[ -n "$out" ]] && echo "[info] stub finding" >"$out"
[[ -n "$jle" ]] && echo '{"template-id":"stub-check","matched-at":"https://10.0.0.1:8443"}' >"$jle"
STUB

make_stub ffuf <<'STUB'
out=""
while [[ $# -gt 0 ]]; do
    [[ "$1" == "-o" ]] && { out="$2"; shift; }
    shift
done
[[ -n "$out" ]] && echo '{"results":[{"url":"https://10.0.0.1:8443/admin","status":200}]}' >"$out"
STUB

make_stub subjs <<'STUB'
cat
STUB

make_stub byp4xx <<'STUB'
echo "403 bypass ok"
STUB

make_stub nmap <<'STUB'
true
STUB

make_stub testssl.sh <<'STUB'
oj=""
while [[ $# -gt 0 ]]; do
    [[ "$1" == "-oJ" ]] && { oj="$2"; shift; }
    shift
done
[[ -n "$oj" ]] && echo '{"scanResult":[{"severity":null,"targetHost":"10.0.0.1"}]}' >"$oj"
STUB

make_stub ssh-audit <<'STUB'
is_json="false"
is_pol="false"
for arg in "$@"; do
    [[ "$arg" == "-jj" ]] && is_json="true"
    [[ "$arg" == "-P" ]] && is_pol="true"
done
if [[ "$is_json" == "true" ]]; then
    echo '{"target":"10.0.0.1:22","passed":false}'
else
    echo "ssh-audit output"
fi
[[ "$is_pol" == "true" ]] && exit 3
exit 0
STUB

make_stub onesixtyone <<'STUB'
host="${@: -1}"
printf '%s [public] Linux fw01 6.1.0\n' "$host"
STUB

make_stub snmpwalk <<'STUB'
oid="${@: -1}"
case "$oid" in
    1.3.6.1.2.1.1)
        printf 'SNMPv2-MIB::sysDescr.0 = STRING: Linux fw01 6.1.0\n'
        printf 'SNMPv2-MIB::sysLocation.0 = STRING: DMZ Gateway Rack 1\n'
        ;;
    1.3.6.1.2.1.4.20)
        printf 'IP-MIB::ipAdEntAddr.10.111.220.254 = IpAddress: 10.111.220.254\n'
        ;;
    1.3.6.1.2.1.4.21)
        printf 'RFC1213-MIB::ipRouteDest.10.111.221.0 = IpAddress: 10.111.221.0\n'
        ;;
esac
STUB

STUB_CONFIG="${TEST_TMP}/stub_config.sh"
cat >"$STUB_CONFIG" <<EOF
NMAP="${STUB_DIR}/nmap"
XMLS="$(command -v xmlstarlet)"
JQ="$(command -v jq)"
WW="${STUB_DIR}/whatweb"
SMBMAP=""
NMBLOOKUP=""
ENUM4LINUX=""
ONESIXTYONE="${STUB_DIR}/onesixtyone"
SNMPWALK="${STUB_DIR}/snmpwalk"
FFUF="${STUB_DIR}/ffuf"
BYP4="${STUB_DIR}/byp4xx"
SUBJS="${STUB_DIR}/subjs"
HTTPX="${STUB_DIR}/httpx"
NUCLEI="${STUB_DIR}/nuclei"
KATANA="${STUB_DIR}/katana"
GOWITNESS="${STUB_DIR}/gowitness"
TESTSSL="${STUB_DIR}/testssl.sh"
SSHAUDIT="${STUB_DIR}/ssh-audit"
VERSION="2.3"
SHOW_BANNER="false"
THREADS=10
RATE_LIMIT=50
SCAN_HEADER="vide-test"
CUSTOM_HEADER=""
PROXY=""
HTTPX_METHODS=""
SS_TIMEOUT=15
GOWITNESS_THREADS=4
WHATWEB_LEVEL=1
NUCLEI_TEMPLATES=""
NUCLEI_CONCURRENCY=10
NUCLEI_BULK_SIZE=15
NUCLEI_TIMEOUT=5
NUCLEI_SEVERITY="low,medium,high,critical"
NUCLEI_EXCLUDE_TAGS="dos,fuzz,intrusive"
NUCLEI_EXTRA_OPTS="-type http -as"
NUCLEI_NET_EXTRA_OPTS="-type network"
SNMP_COMMUNITIES="public,private"
SNMP_TIMEOUT=3
WORDLIST="${REPO_ROOT}/misc/vide.list"
VWORDLIST="${REPO_ROOT}/misc/virtual.list"
FFUF_METHODS="GET"
EXTENSIONS=".php,.html"
FFUF_OUTFORMAT="json"
FFUF_HTML="true"
TESTSSL_EXTRA_OPTS="--connect-timeout 10 --openssl-timeout 5"
SSHAUDIT_POLICY="${REPO_ROOT}/misc/bsi-tr-02102-4.pol"
SSHAUDIT_CONFIG=""
EOF

# ---= 5. Test --verify via symlink (no work dir created) =---
LINK_PATH="${TEST_TMP}/vide-link.sh"
ln -s "${REPO_ROOT}/vide.sh" "$LINK_PATH"
VERIFY_OUT="$(cd "$TEST_TMP" && "$LINK_PATH" --verify -c "$STUB_CONFIG" 2>&1)"
assert_contains "--verify shows gowitness" "$VERIFY_OUT" "gowitness"
assert_contains "--verify shows ssh-policy" "$VERIFY_OUT" "bsi-tr-02102-4.pol"
assert_not_contains "--verify no longer lists webanalyze" "$VERIFY_OUT" "webanalyze"
assert_not_contains "--verify no longer lists nikto" "$VERIFY_OUT" "nikto"
if [[ ! -d "${TEST_TMP}/vide_runs" ]]; then
    pass "--verify creates no workspace directory"
else
    fail "--verify unexpectedly created vide_runs"
fi

# ---= 6. Test stdin + flags + --dry-run =---
: >"$TRACE_LOG"
OUT_DRY="${TEST_TMP}/out_dry"
DRY_OUT="$(printf 'https://10.0.13.37:8443\n' | "${REPO_ROOT}/vide.sh" -sp -sc --all -el -eh --dry-run --no-banner -c "$STUB_CONFIG" -o "$OUT_DRY" --proxy http://127.0.0.1:8080 2>&1)"
assert_contains "stdin + flags + --dry-run runs dry-run" "$DRY_OUT" "[DRY-RUN]"
assert_contains "dry-run logs gowitness --chrome-proxy" "$DRY_OUT" "--chrome-proxy http://127.0.0.1:8080"
assert_contains "dry-run logs ssh-audit BSI policy" "$DRY_OUT" "bsi-tr-02102-4.pol"
if [[ ! -s "$TRACE_LOG" ]]; then
    pass "--dry-run executes zero external binaries"
else
    fail "--dry-run executed binaries: $(cat "$TRACE_LOG")"
fi

# ---= 7. Test Nmap XML (single file & directory, including PTR hostname) + dual-stream =---
XML_DIR="${TEST_TMP}/nmap_xml"
mkdir -p "$XML_DIR"
cat >"${XML_DIR}/scan.xml" <<'EOF'
<?xml version="1.0"?>
<nmaprun>
  <host>
    <address addr="10.0.0.1" addrtype="ipv4"/>
    <ports>
      <port protocol="tcp" portid="22">
        <state state="open"/>
        <service name="ssh" conf="10"/>
      </port>
      <port protocol="tcp" portid="80">
        <state state="open"/>
        <service name="http" conf="10"/>
      </port>
      <port protocol="tcp" portid="8443">
        <state state="open"/>
        <service name="https" conf="2"/>
      </port>
    </ports>
  </host>
  <host>
    <address addr="10.0.0.2" addrtype="ipv4"/>
    <hostnames>
      <hostname name="web.local" type="PTR"/>
    </hostnames>
    <ports>
      <port protocol="tcp" portid="443">
        <state state="open"/>
        <service name="https" conf="10"/>
      </port>
    </ports>
  </host>
</nmaprun>
EOF

: >"$TRACE_LOG"
OUT_FULL="${TEST_TMP}/out_full"
FULL_OUT="$("${REPO_ROOT}/vide.sh" "${XML_DIR}/scan.xml" --all -el -eh -en --dry-run -c "$STUB_CONFIG" -o "$OUT_FULL" --threads 12 --rate-limit 42 --header "X-Test: 1" --proxy "http://127.0.0.1:8080" 2>&1)"
assert_contains "single .xml file ingested and low-conf port skipped without --force" "$FULL_OUT" "confidence is low for: https on 10.0.0.1:8443"
assert_contains "high-conf port runs nsePP in dry-run" "$FULL_OUT" "nsePP.sh for 10.0.0.1:22 (svc=ssh, conf=10)"

# Verify --force overrides low-confidence
OUT_FORCE="${TEST_TMP}/out_force"
FORCE_OUT="$("${REPO_ROOT}/vide.sh" "$XML_DIR" -en --force --dry-run -c "$STUB_CONFIG" -o "$OUT_FORCE" 2>&1)"
assert_contains "--force runs low-confidence nmap port" "$FORCE_OUT" "nsePP.sh for 10.0.0.1:8443 (svc=https, conf=2)"

# ---= 8. Real stub execution of full web + ssl + ssh pipeline & JSONL outputs =---
: >"$TRACE_LOG"
OUT_REAL="${TEST_TMP}/out_real"
"${REPO_ROOT}/vide.sh" "${XML_DIR}/scan.xml" --all -el -eh -c "$STUB_CONFIG" -o "$OUT_REAL" --proxy "http://127.0.0.1:8080/" --header "X-Scope: yes" >/dev/null 2>&1
RUN_DIR="$(find "$OUT_REAL" -mindepth 1 -maxdepth 1 -type d | head -n1)"

assert_file_contains "httpx uses -json and -td" "$TRACE_LOG" "-json"
assert_file_contains "httpx enables -td tech detect" "$TRACE_LOG" "-td"
assert_not_contains "httpx does NOT fire -x ALL by default" "$(cat "$TRACE_LOG")" "-x ALL"
assert_file_contains "httpx wrote scan.jsonl" "${RUN_DIR}/httpx/scan.jsonl" '"tech":["Apache"]'
assert_file_contains "httpx wrote human summary scan.log" "${RUN_DIR}/httpx/scan.log" "https://10.0.0.1:8443 [200]"
assert_file_contains "httpx excludes failed entries from vide_targets.txt" "${RUN_DIR}/vide_targets.txt" "https://10.0.0.1:8443"
assert_not_contains "httpx drops failed URL" "$(cat "${RUN_DIR}/vide_targets.txt")" "9999"

assert_file_contains "katana d0 crawl passes -kf all" "$TRACE_LOG" "-kf all -s breadth-first"
assert_not_contains "katana d0 crawl omits -do out-of-scope flag" "$(cat "$TRACE_LOG")" " -do"

assert_file_contains "gowitness v3 scan file called with sqlite db and jsonl" "$TRACE_LOG" "gowitness scan file -f "
assert_file_contains "gowitness uses --chrome-proxy" "$TRACE_LOG" "--chrome-proxy http://127.0.0.1:8080/"

assert_file_contains "whatweb stripped scheme and trailing slash from --proxy" "$TRACE_LOG" "--proxy 127.0.0.1:8080"
assert_file_contains "whatweb wrote merged all.jsonl" "${RUN_DIR}/whatweb/all.jsonl" '"http_status":200'

NUCLEI_CALLS="$(grep -c '^nuclei ' "$TRACE_LOG" || true)"
assert_eq "nuclei ran once with -l instead of looping per target" "1" "$NUCLEI_CALLS"
assert_file_contains "nuclei uses configured -bulk-size" "$TRACE_LOG" "-bulk-size 15"
assert_file_contains "nuclei applies default severity filter" "$TRACE_LOG" "-severity low,medium,high,critical"
assert_file_contains "nuclei applies default exclude tags" "$TRACE_LOG" "-etags dos,fuzz,intrusive"
assert_file_contains "nuclei passes NUCLEI_EXTRA_OPTS" "$TRACE_LOG" "-type http -as"
assert_file_contains "nuclei passed -jle for JSONL export" "$TRACE_LOG" "-jle ${RUN_DIR}/nuclei/findings.jsonl"
assert_file_contains "nuclei wrote findings.jsonl" "${RUN_DIR}/nuclei/findings.jsonl" '"template-id":"stub-check"'
assert_file_contains "nuclei wrote findings.txt" "${RUN_DIR}/nuclei/findings.txt" "[info] stub finding"

assert_file_contains "ffuf ran without double scheme" "$TRACE_LOG" "-u https://10.0.0.1:8443/app1/FUZZ"
assert_not_contains "ffuf never produces double http://" "$(cat "$TRACE_LOG")" "http://http://"
assert_file_contains "ffuf wrote merged all.jsonl" "${RUN_DIR}/ffuf/all.jsonl" '"status":200'
assert_file_contains "ffuf wrote grep-friendly hits.txt" "${RUN_DIR}/ffuf/hits.txt" "https://10.0.0.1:8443/admin"
assert_file_contains "ffuf writes offline report.html by default" "${RUN_DIR}/ffuf/report.html" "https://10.0.0.1:8443/admin"
assert_not_contains "ffuf report.html has no external script src" "$(cat "${RUN_DIR}/ffuf/report.html")" "<script src="

assert_file_contains "virtual.sh sets Host without port or path" "$TRACE_LOG" "-H Host: FUZZ.10.0.0.1"
assert_file_contains "virtual.sh outputs .json extension" "$TRACE_LOG" "${RUN_DIR}/virtual/https_10.0.0.1_8443.json"
assert_file_contains "virtual.sh wrote merged all.jsonl" "${RUN_DIR}/virtual/all.jsonl" '"status":200'
assert_file_contains "virtual.sh wrote grep-friendly hits.txt" "${RUN_DIR}/virtual/hits.txt" "https://10.0.0.1:8443/admin"
assert_file_contains "virtual.sh writes offline report.html by default" "${RUN_DIR}/virtual/report.html" "https://10.0.0.1:8443/admin"
VHOST_CALLS="$(grep -c "Host: FUZZ\." "$TRACE_LOG" || true)"
assert_eq "virtual.sh deduplicated to 2 unique base hosts" "2" "$VHOST_CALLS"

assert_file_contains "byp4xx wired -t, -x, and -H flags" "$TRACE_LOG" "byp4xx --all -t 10 -H X-Scope: yes -x 127.0.0.1:8080"
assert_file_contains "katana+subjs wrote JS crawl output" "${RUN_DIR}/subjs/https_10.0.0.1_8443_app1.txt" "main.js"

assert_file_contains "testssl uses --connect-timeout 10" "$TRACE_LOG" "--connect-timeout 10"
assert_file_contains "testssl targeted 10.0.0.1:8443" "$TRACE_LOG" "10.0.0.1:8443"
assert_file_contains "testssl wrote merged all.jsonl" "${RUN_DIR}/testssl/all.jsonl" '"targetHost":"10.0.0.1"'

assert_file_contains "ssh-audit ran default BSI policy" "$TRACE_LOG" "ssh-audit -P ${REPO_ROOT}/misc/bsi-tr-02102-4.pol -p 22 10.0.0.1"
assert_file_contains "ssh-audit wrote merged all.jsonl" "${RUN_DIR}/ssh-audit/all.jsonl" '"target":"10.0.0.1:22"'
assert_file_contains "ssh-audit wrote merged policy_all.jsonl" "${RUN_DIR}/ssh-audit/policy_all.jsonl" '"passed":false'

assert_file_contains "nmap XML prefers PTR hostname when present" "${RUN_DIR}/host_port.txt" "web.local:443"
assert_not_contains "nmap XML does not leak duplicate IP when PTR exists" "$(cat "${RUN_DIR}/host_port.txt")" "10.0.0.2:443"
assert_file_contains "vide.log recorded non-empty commands" "${RUN_DIR}/vide.log" "gowitness"
assert_file_contains "run_meta.json written with counts and modules" "${RUN_DIR}/run_meta.json" '"raw_targets": 4'

# Verify --ssh-policy none skips policy check & bare host defaults to port 22
: >"$TRACE_LOG"
OUT_NOPOL="${TEST_TMP}/out_nopol"
"${REPO_ROOT}/vide.sh" "10.0.0.9" -eh --ssh-policy none -c "$STUB_CONFIG" -o "$OUT_NOPOL" >/dev/null 2>&1
assert_file_contains "ssh-audit defaults bare host to port 22" "$TRACE_LOG" "ssh-audit -v -p 22 10.0.0.9"
assert_not_contains "--ssh-policy none skips -P flag" "$(cat "$TRACE_LOG")" " -P "

# Verify --https-only filters web targets (and nuclei without -nh when -sp is used)
: >"$TRACE_LOG"
OUT_HTTPS="${TEST_TMP}/out_https"
"${REPO_ROOT}/vide.sh" "${XML_DIR}/scan.xml" -sc -eu --https-only -c "$STUB_CONFIG" -o "$OUT_HTTPS" >/dev/null 2>&1
HTTPS_RUN="$(find "$OUT_HTTPS" -mindepth 1 -maxdepth 1 -type d | head -n1)"
assert_file_contains "--https-only writes https_servers.txt" "${HTTPS_RUN}/https_servers.txt" "https://10.0.0.1:8443"
assert_file_contains "nuclei uses -nh when httpx ran" "$TRACE_LOG" " -nh"

# Verify missing binary warns and skips cleanly
MISS_CONFIG="${TEST_TMP}/miss_config.sh"
cp "$STUB_CONFIG" "$MISS_CONFIG"
sed -i 's|^GOWITNESS=.*|GOWITNESS="/nonexistent/gowitness"|' "$MISS_CONFIG"
OUT_MISS="${TEST_TMP}/out_miss"
MISS_OUT="$("${REPO_ROOT}/vide.sh" "https://10.0.0.1" -sp -sc -es -c "$MISS_CONFIG" -o "$OUT_MISS" 2>&1)"
assert_contains "missing binary warns and skips cleanly" "$MISS_OUT" "gowitness not found (skipping)"

# ---= 9. Regression tests: IPv6, UDP exclusion, --prefer-ip, HTTP-400 filter, PTR fallback, byp4xx root skip, --vhost-domain =---
REG_XML="${TEST_TMP}/regression.xml"
cat >"$REG_XML" <<'EOF'
<?xml version="1.0"?>
<nmaprun>
  <host>
    <address addr="10.111.220.10" addrtype="ipv4"/>
    <hostnames>
      <hostname name="web01.limen.internal" type="PTR"/>
    </hostnames>
    <ports>
      <port protocol="tcp" portid="443">
        <state state="open"/>
        <service name="http" tunnel="ssl" conf="10"/>
      </port>
      <port protocol="udp" portid="5353">
        <state state="open"/>
        <service name="mdns" conf="10"/>
      </port>
    </ports>
  </host>
  <host>
    <address addr="fd00:111:220::20" addrtype="ipv6"/>
    <ports>
      <port protocol="tcp" portid="443">
        <state state="open"/>
        <service name="https" conf="10"/>
      </port>
      <port protocol="tcp" portid="22">
        <state state="open"/>
        <service name="ssh" conf="10"/>
      </port>
    </ports>
  </host>
</nmaprun>
EOF

# 9a. --prefer-ip + UDP exclusion + IPv6 bracketing + XML service filtering for -el / -eh
: >"$TRACE_LOG"
OUT_REG1="${TEST_TMP}/out_reg1"
"${REPO_ROOT}/vide.sh" "$REG_XML" --prefer-ip -el -eh -c "$STUB_CONFIG" -o "$OUT_REG1" >/dev/null 2>&1
REG1_RUN="$(find "$OUT_REG1" -mindepth 1 -maxdepth 1 -type d | head -n1)"
assert_file_contains "--prefer-ip uses IPv4 over PTR hostname" "${REG1_RUN}/host_port.txt" "10.111.220.10:443"
assert_not_contains "--prefer-ip omits PTR hostname" "$(cat "${REG1_RUN}/host_port.txt")" "web01.limen.internal"
assert_not_contains "UDP ports excluded from host_port.txt" "$(cat "${REG1_RUN}/host_port.txt")" "5353"
assert_file_contains "IPv6 addresses bracketed in host_port.txt" "${REG1_RUN}/host_port.txt" "[fd00:111:220::20]:443"
assert_file_contains "testssl passes -6 for IPv6 target" "$TRACE_LOG" "testssl.sh -6 "
assert_not_contains "testssl skips SSH port 22 via XML metadata" "$(grep '^testssl.sh ' "$TRACE_LOG" || true)" "]:22"
assert_file_contains "ssh-audit receives unbracketed IPv6 host with -p 22" "$TRACE_LOG" "ssh-audit -v -p 22 fd00:111:220::20"
assert_not_contains "ssh-audit skips HTTPS port 443 via XML metadata" "$(grep '^ssh-audit ' "$TRACE_LOG" || true)" "-p 443"

# 9b. httpx PTR->IP DNS fallback + plain HTTP 400-on-HTTPS-port suppression + byp4xx root-URL guard + --vhost-domain
make_stub httpx <<'STUB'
out=""
list=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        -o) out="$2"; shift ;;
        -l) list="$2"; shift ;;
    esac
    shift
done
if grep -q "web01.limen.internal" "$list" 2>/dev/null; then
    cat >"$out" <<'JSON'
{"url":"https://web01.limen.internal:443","input":"web01.limen.internal:443","failed":true,"error":"cause=\"no address found for host\""}
JSON
else
    cat >"$out" <<'JSON'
{"url":"https://10.111.220.10:443","input":"10.111.220.10:443","status_code":200,"title":"Limen","tech":["nginx"],"failed":false}
{"url":"http://10.111.220.10:443","input":"10.111.220.10:443","status_code":400,"title":"400 Bad Request","tech":["nginx"],"failed":false}
JSON
fi
STUB

: >"$TRACE_LOG"
OUT_REG2="${TEST_TMP}/out_reg2"
"${REPO_ROOT}/vide.sh" "$REG_XML" -sc -eb -ev --vhost-domain limen.internal -c "$STUB_CONFIG" -o "$OUT_REG2" >/dev/null 2>&1
REG2_RUN="$(find "$OUT_REG2" -mindepth 1 -maxdepth 1 -type d | head -n1)"
assert_file_contains "httpx retries unresolvable PTR via XML IP" "${REG2_RUN}/https_servers.txt" "https://10.111.220.10:443"
assert_not_contains "httpx drops plain HTTP 400 on live HTTPS port" "$(cat "${REG2_RUN}/http_servers.txt")" "http://10.111.220.10:443"
assert_not_contains "byp4xx skips path-less root URLs" "$(cat "$TRACE_LOG")" "byp4xx "
assert_file_contains "virtual.sh honors --vhost-domain" "$TRACE_LOG" "-H Host: FUZZ.limen.internal"

# ---= 10. Regression tests: STARTTLS auto-detection from XML and piped `nex tls` lines =---
ST_XML="${TEST_TMP}/starttls.xml"
cat >"$ST_XML" <<'EOF'
<?xml version="1.0"?>
<nmaprun>
  <host>
    <address addr="10.111.221.46" addrtype="ipv4"/>
    <ports>
      <port protocol="tcp" portid="25">
        <state state="open"/>
        <service name="smtp" conf="10"/>
      </port>
      <port protocol="tcp" portid="465">
        <state state="open"/>
        <service name="smtp" tunnel="ssl" conf="10"/>
      </port>
    </ports>
  </host>
  <host>
    <address addr="fd00:111:221::48" addrtype="ipv6"/>
    <ports>
      <port protocol="tcp" portid="5432">
        <state state="open"/>
        <service name="postgresql" conf="10"/>
      </port>
    </ports>
  </host>
</nmaprun>
EOF

: >"$TRACE_LOG"
OUT_ST1="${TEST_TMP}/out_st1"
"${REPO_ROOT}/vide.sh" "$ST_XML" -el -c "$STUB_CONFIG" -o "$OUT_ST1" >/dev/null 2>&1
assert_file_contains "XML STARTTLS adds --starttls smtp on port 25" "$TRACE_LOG" "--starttls smtp"
assert_file_contains "XML STARTTLS adds -6 --starttls postgres on IPv6 5432" "$TRACE_LOG" "testssl.sh -6 "
assert_file_contains "XML STARTTLS passes postgres protocol for 5432" "$TRACE_LOG" "--starttls postgres"
assert_not_contains "Implicit TLS (tunnel=ssl on 465) omits --starttls" "$(grep '10.111.221.46:465' "$TRACE_LOG" || true)" "--starttls"

: >"$TRACE_LOG"
OUT_ST2="${TEST_TMP}/out_st2"
printf -- '--starttls smtp 10.111.221.46:25\n--starttls ldap 10.111.221.10:389\n--starttls postgres [fd00:111:221::48]:5432\n10.111.220.10:443\n' \
    | "${REPO_ROOT}/vide.sh" -el -c "$STUB_CONFIG" -o "$OUT_ST2" >/dev/null 2>&1
assert_file_contains "piped nex tls preserves --starttls ldap" "$TRACE_LOG" "--starttls ldap"
assert_file_contains "piped nex tls preserves --starttls postgres with -6" "$TRACE_LOG" "--starttls postgres"
assert_not_contains "piped direct TLS 443 omits --starttls" "$(grep '10.111.220.10:443' "$TRACE_LOG" || true)" "--starttls"

# ---= 11. Regression tests: SNMP triage (-eg) and Nuclei network pass (-eN) =---
SNMP_ONLY_XML="${TEST_TMP}/snmp_only.xml"
cat >"$SNMP_ONLY_XML" <<'EOF'
<?xml version="1.0"?>
<nmaprun>
  <host>
    <address addr="10.111.220.254" addrtype="ipv4"/>
    <ports>
      <port protocol="udp" portid="161">
        <state state="open"/>
        <service name="snmp" conf="10"/>
      </port>
      <port protocol="udp" portid="53">
        <state state="open"/>
        <service name="domain" conf="10"/>
      </port>
    </ports>
  </host>
</nmaprun>
EOF

: >"$TRACE_LOG"
OUT_SNMP="${TEST_TMP}/out_snmp"
"${REPO_ROOT}/vide.sh" "$SNMP_ONLY_XML" -eg -c "$STUB_CONFIG" -o "$OUT_SNMP" >/dev/null 2>&1
SNMP_RUN="$(find "$OUT_SNMP" -mindepth 1 -maxdepth 1 -type d | head -n1)"
assert_file_contains "UDP-only XML runs onesixtyone on 10.111.220.254" "$TRACE_LOG" "onesixtyone -c"
assert_file_contains "snmpwalk queries system OID (1.3.6.1.2.1.1)" "$TRACE_LOG" "1.3.6.1.2.1.1"
assert_file_contains "snmpwalk queries ipAddrTable (1.3.6.1.2.1.4.20)" "$TRACE_LOG" "1.3.6.1.2.1.4.20"
assert_file_contains "snmpwalk queries ipRouteTable (1.3.6.1.2.1.4.21)" "$TRACE_LOG" "1.3.6.1.2.1.4.21"
assert_not_contains "snmp module skips non-SNMP UDP port 53" "$(grep '^snmpwalk ' "$TRACE_LOG" || true)" ":53 "
assert_file_contains "snmp/all.jsonl records matched community" "${SNMP_RUN}/snmp/all.jsonl" '"community":"public"'
assert_file_contains "snmp/all.jsonl records sys_descr" "${SNMP_RUN}/snmp/all.jsonl" '"sys_descr":"Linux fw01 6.1.0"'
assert_file_contains "run_meta.json records snmp module" "${SNMP_RUN}/run_meta.json" '"snmp"'

# 11b. Nuclei network pass (-eN) paired with web (-eu): excludes live HTTP/80, scans Redis/6379
NET_XML="${TEST_TMP}/net_mixed.xml"
cat >"$NET_XML" <<'EOF'
<?xml version="1.0"?>
<nmaprun>
  <host>
    <address addr="10.111.221.40" addrtype="ipv4"/>
    <ports>
      <port protocol="tcp" portid="80">
        <state state="open"/>
        <service name="http" conf="10"/>
      </port>
      <port protocol="tcp" portid="6379">
        <state state="open"/>
        <service name="redis" conf="10"/>
      </port>
    </ports>
  </host>
</nmaprun>
EOF

make_stub httpx <<'STUB'
out=""
while [[ $# -gt 0 ]]; do
    [[ "$1" == "-o" ]] && { out="$2"; shift; }
    shift
done
if [[ -n "$out" ]]; then
    cat >"$out" <<'JSON'
{"url":"http://10.111.221.40:80","input":"10.111.221.40:80","status_code":200,"title":"Web","failed":false}
JSON
fi
STUB

: >"$TRACE_LOG"
OUT_NET="${TEST_TMP}/out_net"
"${REPO_ROOT}/vide.sh" "$NET_XML" -eu -eN -c "$STUB_CONFIG" -o "$OUT_NET" >/dev/null 2>&1
NET_RUN="$(find "$OUT_NET" -mindepth 1 -maxdepth 1 -type d | head -n1)"
assert_file_contains "nuclei_net writes non-HTTP Redis target to net_targets.txt" "${NET_RUN}/nuclei/net_targets.txt" "10.111.221.40:6379"
assert_not_contains "nuclei_net deduplicates live HTTP port 80" "$(cat "${NET_RUN}/nuclei/net_targets.txt")" "10.111.221.40:80"
assert_file_contains "nuclei_net invokes nuclei with -type network" "$TRACE_LOG" "-type network"
assert_file_contains "nuclei_net writes net_findings.jsonl" "${NET_RUN}/nuclei/net_findings.jsonl" '"template-id":"stub-check"'
assert_file_contains "nuclei_net writes net_findings.txt" "${NET_RUN}/nuclei/net_findings.txt" "[info] stub finding"
assert_file_contains "run_meta.json records nuclei_net module" "${NET_RUN}/run_meta.json" '"nuclei_net"'
assert_file_contains "summary.txt written with SNMP count" "${SNMP_RUN}/summary.txt" "SNMP hits: 1 hosts walked"
assert_file_contains "summary.txt written with Nuclei web and net counts" "${NET_RUN}/summary.txt" "NucleiNet: 1 infra findings"
assert_file_contains "summary.txt written with SSH policy fail count" "${OUT_REG1}/$(basename "$REG1_RUN")/summary.txt" "1/1 policy failed"
assert_file_contains "summary.txt written with TLS JSON count" "${OUT_REG1}/$(basename "$REG1_RUN")/summary.txt" "TLS audit: 2 JSON reports"

printf '\n=== Test Summary: %d passed, %d failed ===\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
