# ---= vide.sh configuration =---
# shellcheck disable=SC2034
# Declarative configuration only (no filesystem side effects).
# Leave binary paths empty to auto-discover via PATH and common tool directories
# (~/.pdtm/go/bin, ~/go/bin, ~/.local/bin, /usr/local/bin, /usr/bin, ~/tools/...),
# or set an explicit path to override auto-discovery.

# ---= bins =---
NMAP=""
XMLS=""
JQ=""
WW=""
SMBMAP=""
NMBLOOKUP=""
ENUM4LINUX=""
FFUF=""
BYP4=""
SUBJS=""
HTTPX=""
NUCLEI=""
KATANA=""
GOWITNESS=""
TESTSSL=""
SSHAUDIT=""
ONESIXTYONE=""
SNMPWALK=""

# ---= general =---
VERSION="2.3"
SHOW_BANNER="true"
THREADS=40
RATE_LIMIT=100
SCAN_HEADER="github.com/dreizehnutters/vide"
CUSTOM_HEADER=""
PROXY=""
PREFER_IP="false"
VHOST_DOMAIN=""

# ---= httpx =---
# Leave empty for safe default GET probing; set e.g. "GET,HEAD,OPTIONS" or "ALL" if desired
HTTPX_METHODS=""

# ---= screenshots (gowitness v3) =---
SS_TIMEOUT=30
GOWITNESS_THREADS=6
# gowitness v3 driver: "gorod" avoids chromedp multi-thread deadline timeouts (or set "chromedp")
GOWITNESS_DRIVER="gorod"

# ---= whatweb =---
WHATWEB_LEVEL=3

# ---= nuclei =---
NUCLEI_TEMPLATES="${HOME}/tools/nuclei-templates"
NUCLEI_CONCURRENCY=25
NUCLEI_BULK_SIZE=25
NUCLEI_TIMEOUT=5
# Fast, engagement-safe defaults (HTTP-only, Wappalyzer tech-matched automatic scan,
# excluding info duplication and DoS/fuzz/intrusive templates). Clear any of these in a
# custom config for a full unfiltered template sweep.
NUCLEI_SEVERITY="low,medium,high,critical"
NUCLEI_EXCLUDE_TAGS="dos,fuzz,intrusive"
NUCLEI_EXTRA_OPTS="-type http -as"
NUCLEI_NET_EXTRA_OPTS="-type network"

# ---= ffuf / virtual hosts =---
WORDLIST="${SCRIPTPATH}/misc/vide.list"
VWORDLIST="${SCRIPTPATH}/misc/virtual.list"
# Comma-separated HTTP methods for directory brute forcing (default GET to avoid unintended POST state changes)
FFUF_METHODS="GET"
EXTENSIONS=".php,.html,.aspx,.asp,.cgi,.jsp"
FFUF_OUTFORMAT="json"
# Generate a merged, offline HTML report (ffuf/report.html & virtual/report.html) by default (disable via --no-ffuf-html)
FFUF_HTML="true"

# ---= testssl.sh =---
# Fast, complete TLS audit (add -E if an exhaustive per-protocol cipher list is required)
TESTSSL_EXTRA_OPTS="--connect-timeout 10 --openssl-timeout 10 -p -s -S -P -U --warnings off --color 0 --mapping no-openssl"

# ---= ssh-audit =---
# Default BSI TR-02102-4 aligned policy file; set to "none" or "" to disable policy check,
# or pass a built-in ssh-audit policy name / custom .pol file path (or use --ssh-policy).
SSHAUDIT_POLICY="${SCRIPTPATH}/misc/bsi-tr-02102-4.pol"
SSHAUDIT_CONFIG=""

# ---= SNMP (onesixtyone + snmpwalk) =---
SNMP_COMMUNITIES="public,private"
SNMP_TIMEOUT=3
