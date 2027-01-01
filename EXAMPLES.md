# Hands-On Examples

This walkthrough demonstrates `vide.sh` flags end-to-end against a multi-zone internal lab dataset (DMZ IPv4, internal IPv4, and routed IPv6) with internal DNS, mixed web stacks, SSH/TLS/STARTTLS, and SNMP.

---

## 1. Environment Verification & Dry-Run (`--verify`, `--dry-run`)

Always check discovered binaries and assets (wordlist, vhost wordlist, BSI SSH policy) before running, and preview generated commands with `--dry-run`:

```bash
# Check auto-discovered tools and bundled assets (creates no workspace)
vide.sh --verify

# Preview the exact command pipeline without executing external binaries
vide.sh dmz.xml --all -el -eh --ffuf-html --proxy http://127.0.0.1:8080 --dry-run
```

---

## 2. Full Dual-Stream Run on Nmap XML (`-es -ew -ef -eb -el -eh --ffuf-html`)

Feed any Nmap XML directly to run both the **web stream** (`httpx` -> `katana` -> `gowitness`, `whatweb`, `ffuf`, `byp4xx`) and the **service stream** (XML-scoped `testssl.sh` + BSI TR-02102-4 `ssh-audit`) in one pass:

```bash
vide.sh dmz.xml -es -ew -ef -eb -el -eh --ffuf-html -o ./vide_out
```

### Real captured outputs

**1) `httpx/scan.log` (live web detection + Wappalyzer tech, with automatic PTR->IP fallback):**

```text
http://10.111.220.10:80 [200] [Limen Corp] [Nginx:1.26.3]
https://10.111.220.10:443 [200] [Limen Corp] [Nginx:1.26.3]
http://10.111.220.14:8080 [404] [HTTP Status 404 - Not Found] []
http://10.111.220.16:80 [200] [Welcome to nginx!] [Nginx:1.18.0]
http://10.111.220.17:80 [200] [] [Apache HTTP Server:2.4.57,UNIX]
http://10.111.220.18:80 [200] [] [Caddy]
http://10.111.220.22:80 [200] [Limen Corp - Edge Services] [Nginx:1.26.3]
https://10.111.220.254:8443 [200] [Cisco ASDM - LIMEN-FW01] []
```

**2) `whatweb/brief_all.log` (stack & version drift across peer hosts):**

```text
http://10.111.220.10:80     [200 OK] HTML5, HTTPServer[nginx/1.26.3], Title[Limen Corp]
http://10.111.220.14:8080   [404 Not Found] Apache-Tomcat[9.0.96]
http://10.111.220.16:80     [200 OK] HTML5, HTTPServer[nginx/1.18.0], Title[Welcome to nginx!]
http://10.111.220.17:80     [200 OK] Apache[2.4.57][Default], HTTPServer[Unix][Apache/2.4.57 (Unix)]
http://10.111.220.18:80     [200 OK] HTTPServer[Caddy]
https://10.111.220.254:8443 [200 OK] HTTPServer[Cisco ASDM/7.18], Title[Cisco ASDM - LIMEN-FW01]
```

**3) `ffuf/hits.txt` (grep-friendly TSV; plus offline searchable `ffuf/report.html` when `--ffuf-html` is passed):**

```text
200	129	http://10.111.220.22:80/status
200	1324	http://10.111.220.10:80/index.html
301	313	http://10.111.220.17:80/backup	-> http://10.111.220.17/backup/
301	314	http://10.111.220.17:80/private	-> http://10.111.220.17/private/
301	314	http://10.111.220.17:80/uploads	-> http://10.111.220.17/uploads/
```

**4) `screenshots/gowitness.sqlite3` (`gowitness report server` gallery):**

![gowitness v3 Gallery dashboard](docs/gowitness-dashboard.png)

**5) `ssh-audit/*_policy.txt` (default BSI TR-02102-4 SSH compliance check):**

```text
Host:   10.111.220.254
Policy: BSI TR-02102-4 (SSH) (version 1)
Result: Failed

Errors:
  * Ciphers did not match.      (chacha20-poly1305@openssh.com offered)
  * Compression did not match.  (zlib@openssh.com offered)
  * Key exchanges did not match (diffie-hellman-group14-sha256 offered)
  * MACs did not match.         (hmac-sha1 / umac-* offered)
```

---

## 3. Targeted Web Pass: Nuclei, VHost Fuzzing & JS Crawl (`-sc`, `-eu`, `-ev`, `-ej`, `--vhost-domain`)

```bash
# Skip katana crawl (-sc), run tech-matched Nuclei (-eu) + virtual host fuzzing (-ev) against a custom domain
vide.sh "10.111.220.17:80" -sc -eu -ev --vhost-domain limen.internal --ffuf-html

# Include JS URL discovery (-ej), custom auth header, Burp proxy, and tuned concurrency/rate limit
vide.sh dmz.xml --https-only -eu -ej \
  --header "Authorization: Bearer <token>" \
  --proxy http://127.0.0.1:8080 \
  --threads 20 --rate-limit 50
```

Sample `nuclei/findings.txt` from the targeted `-eu` run on `10.111.220.17:80`:

```text
[backup-directory-listing] [http] [low] http://10.111.220.17:80/backup/
[apache-detect] [http] [info] http://10.111.220.17:80 ["Apache/2.4.57 (Unix)"]
[options-method] [http] [info] http://10.111.220.17:80 ["POST,OPTIONS,HEAD,GET,TRACE"]
[http-trace:trace-request] [http] [info] http://10.111.220.17:80
[http-missing-security-headers:strict-transport-security] [http] [info] http://10.111.220.17:80
```

---

## 4. Service-Only, IPv6, SNMP & Nuclei Network Passes (`-el`, `-eh`, `-eg`, `-eN`, `--prefer-ip`, `--ssh-policy`)

When only network/service modules are enabled, `httpx` and `katana` are skipped automatically:

```bash
# IPv6 XML -> auto-passes -6 to testssl.sh (with STARTTLS detection) and unbracketed host + -p to ssh-audit
vide.sh ipv6.xml -el -eh

# Prefer XML IP addresses over internal PTR hostnames when local DNS cannot resolve them
vide.sh dmz.xml --prefer-ip -el -eh

# Override or disable the bundled BSI SSH policy
vide.sh "10.111.220.254:22" -eh --ssh-policy "Hardened OpenSSH Server v9.6 (version 1)"
vide.sh "10.111.220.254:22" -eh --ssh-policy none

# SNMP community discovery + bounded system/interface/route walk (UDP/161) -> snmp/all.jsonl
vide.sh dmz.xml -eg

# Nuclei network/infrastructure pass (-type network) on non-HTTP TCP ports -> nuclei/net_findings.txt
vide.sh dmz.xml -eN

# Run Nmap NSE scripts (-en) including low-confidence services (--force)
vide.sh dmz.xml -en --force
```

---

## 5. Piping from `nex` & Feeding `TLSView`

```bash
# Pipe SSH sockets straight from nex into BSI TR-02102-4 auditing
nex view merged.xml --sockets ssh | vide.sh -eh

# Pipe direct TLS and STARTTLS lines straight from nex tls into testssl.sh (-el)
nex tls merged.xml | vide.sh -el

# Skip httpx probing (-sp) on an already-verified URL list
nex urls merged.xml -p http | vide.sh -sp -sc -es -ew --http-only

# Hand the resulting testssl/ directory directly to TLSView
python3 tlsview.py ./vide_runs/vide_*/testssl/ --policy policies/bsi-tr-02102-2.json -o tls-bsi.html
```

---

## 6. End-of-Run Artifacts (`summary.txt` & `run_meta.json`)

Every run finishes by printing and saving `summary.txt` alongside `run_meta.json`:

```text
=== vide.sh Run Summary ===
Workspace: /path/to/vide_runs/vide_2027-01-01_070310
Targets:   13
Web live:  8 (7 http / 3 https)
Screens:   8 captured (screenshots/)
WhatWeb:   8 records (whatweb/brief_all.log)
ffuf hits: 15 (ffuf/hits.txt, ffuf/report.html)
SSH audit: 1 hosts (1/1 policy failed) (ssh-audit/)
TLS audit: 3 JSON reports (testssl/)
```
