#!/bin/bash
# verify.sh - per-fault state check for the FAE practice labs. RUNS ON THE PROXMOX HOST.
#
#   verify.sh <lab1|lab2|lab3|lab4|all> [--expect armed|fixed|report] [--brief]
#
# READ-ONLY: every probe is a `pct exec <ct> -- bash -c '<read-only snippet>'`.
# Nothing is written, restarted or flushed in any guest. (It does send a few
# pings, which is what a learner would do anyway.)
#
# Each fault is reported twice:
#   live  = is the fault in effect right now
#   boot  = would it come back after a reboot (the lab's re-arm path / config source)
# plus one E2E row per lab: the ticket's own symptom, observed with ordinary tools.
#
#   --expect armed   exit 0 only if every fault is live AND boot-persistent AND the
#                    symptom reproduces (this is what `reset` runs after a rollback)
#   --expect fixed   exit 0 only if every fault is gone live AND at boot AND the
#                    symptom is gone (the "did the learner finish properly" check)
#   --expect report  (default) print the state, exit 0 unless a probe errored
#
# FAIL CLOSED: a pct failure, a missing tool, a stopped CT or an unparseable probe
# answer is ERROR, which is never "armed" and never "fixed", and always exits 1.
# Exit codes: 0 as expected, 1 mismatch or error, 2 usage.
#
# Fault numbering matches fae/SOLUTIONS.md. Output uses indices only (F1, F2, F3);
# what each index means lives in the probe snippets below. Do not read them if you
# intend to practise the lab.
# Probe snippets are deliberately single-quoted: they expand inside the guest, not here.
# shellcheck disable=SC2016,SC2034,SC2329
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh" || { echo "cannot source lib/common.sh"; exit 2; }

# ---- lab-owned re-arm paths (renamed to plausible system names, see design-spec) ----
L1_UNIT="plant-segment-profile.service"; L1_SCRIPT="/usr/local/sbin/plant-segment-profile.sh"
L4_UNIT="plant-name-profile.service";    L4_SCRIPT="/usr/local/sbin/plant-name-profile.sh"

# Lab 3 dataset fingerprints (sha256). gen-syslog.sh uses a portable PRNG, so these
# are identical on every machine; tests/test-lab3-key.sh fails if they drift.
L3_SHA_SYSLOG="db57bec4fd18d4836347af81753a6ea2db2903f263f75f1f186dab5344daa866"
L3_SHA_AUTH="6ad1cd582bb76058c6b2e10237ed4c56ca72b28d5ddf8b187afb16378920384c"

EXPECT="report"; BRIEF=0; TARGET=""
usage() { echo "usage: $0 <lab1|lab2|lab3|lab4|all> [--expect armed|fixed|report] [--brief]" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --expect) [ $# -ge 2 ] || usage; EXPECT="$2"; shift 2 ;;
    --brief)  BRIEF=1; shift ;;
    lab1|lab2|lab3|lab4|all) [ -z "$TARGET" ] || usage; TARGET="$1"; shift ;;
    *) usage ;;
  esac
done
[ -n "$TARGET" ] || usage
case "$EXPECT" in armed|fixed|report) ;; *) usage ;; esac

# ---------------------------------------------------------------------------
# probe <ct> <label> <snippet>  ->  PROBE_RESULT = PRESENT | ABSENT | ERROR
# The snippet must print exactly one of PRESENT / ABSENT as its LAST line.
# Anything else (rc != 0, empty output, a tool-missing message) is ERROR.
# The first snippet line is a "# probe:<label>" comment: documentation, and the
# hook the test suite's fake pct keys on.
# ---------------------------------------------------------------------------
PROBE_RESULT=ERROR
probe() {
  local id="$1" label="$2" script="$3" out rc tok
  PROBE_RESULT=ERROR
  assert_safe_ctid "$id"
  ct_running "$id" || return 0
  out=$(timeout -k 5 90 pct exec "$id" -- bash -c "# probe:${label}
${script}" </dev/null 2>/dev/null); rc=$?
  [ "$rc" -eq 0 ] || return 0
  tok=$(printf '%s\n' "$out" | tail -n 1 | tr -d '[:space:]')
  case "$tok" in PRESENT|ABSENT) PROBE_RESULT="$tok" ;; esac
  return 0
}

# Shared snippet fragments (plain text, inlined into probes) -------------------
# unit_probe <unit> <script>: PRESENT only if the unit is enabled AND its script exists.
unit_snippet() {
  cat <<EOF
st=\$(systemctl is-enabled $1 2>&1)
case "\$st" in
  enabled|enabled-runtime) if [ -x $2 ]; then echo PRESENT; else echo ABSENT; fi ;;
  disabled|masked|masked-runtime|static|linked|not-found|*"No such file"*|*"not-found"*) echo ABSENT ;;
  *) echo ERROR ;;
esac
EOF
}

# Effective net.ipv4.ip_forward value from the boot-time config files alone:
# /etc/sysctl.d/*.conf in C-locale basename order (what systemd-sysctl does at boot);
# /etc/sysctl.conf only counts via a symlink in that directory; last assignment wins.
SYSCTL_EFF_SNIPPET='
eff=""
SD="${SD:-/etc/sysctl.d}"
for f in $(ls "$SD"/*.conf 2>/dev/null | awk -F/ "{print \$NF\" \"\$0}" | LC_ALL=C sort | awk "{print \$2}"); do
  [ -r "$f" ] || continue
  v=$(awk -F= -v k="$KEY" "/^[[:space:]]*[#;]/ {next} { kk=\$1; gsub(/[[:space:]]/,\"\",kk); gsub(\"/\",\".\",kk); sub(/^-/,\"\",kk); if (kk==k) { v=\$2; gsub(/^[[:space:]]+|[[:space:]]+\$/,\"\",v); val=v } } END { print val }" "$f") || { echo ERROR; exit 0; }
  [ -n "$v" ] && eff="$v"
done
'

# ---------------------------------------------------------------------------
# Result store: LIVE[lab.F], BOOT[lab.F], E2E[lab]
# ---------------------------------------------------------------------------
declare -A LIVE=() BOOT=() CTOF=() E2E=()
FAULTS_OF_lab1="F1 F2 F3"; FAULTS_OF_lab2="F1 F2 F3"; FAULTS_OF_lab4="F1 F2 F3"

# merge: combine several boot probe results for one fault: any ERROR -> ERROR,
# else any PRESENT -> PRESENT, else ABSENT.
merge() {
  local key="$1" new="$2" cur="${BOOT[$1]:-}"
  if [ "$cur" = "ERROR" ] || [ "$new" = "ERROR" ]; then BOOT[$key]=ERROR
  elif [ "$cur" = "PRESENT" ] || [ "$new" = "PRESENT" ]; then BOOT[$key]=PRESENT
  else BOOT[$key]=ABSENT; fi
}
setlive() { LIVE[$1]="$2"; }

# ---------------------------------------------------------------------------
# lab 1: CT 201 (A), CT 202 (B)
# ---------------------------------------------------------------------------
check_lab1() {
  CTOF[lab1.F1]=202; CTOF[lab1.F2]=202; CTOF[lab1.F3]=201

  probe 202 lab1.F1.live '
command -v nft >/dev/null 2>&1 || { echo ERROR; exit 0; }
rs=$(nft list ruleset 2>&1) || { echo ERROR; exit 0; }
hit=$(printf "%s\n" "$rs" | awk "/echo-request/ && /drop/ {print 1; exit}")
if [ "$hit" = "1" ]; then echo PRESENT; else echo ABSENT; fi'
  setlive lab1.F1 "$PROBE_RESULT"

  probe 202 lab1.F2.live '
a=$(cat /proc/sys/net/ipv4/conf/all/rp_filter 2>/dev/null) || { echo ERROR; exit 0; }
e=$(cat /proc/sys/net/ipv4/conf/eth1/rp_filter 2>/dev/null) || { echo ERROR; exit 0; }
case "$a$e" in *[!0-9]*|"") echo ERROR; exit 0 ;; esac
m=$a; [ "$e" -gt "$m" ] && m=$e
r=$(ip rule show 2>&1) || { echo ERROR; exit 0; }
t=$(ip route show table 100 2>&1) || { echo ERROR; exit 0; }
command -v nft >/dev/null 2>&1 || { echo ERROR; exit 0; }
n=$(nft list ruleset 2>&1) || { echo ERROR; exit 0; }
pr=0; pt=0; pm=0
case "$r" in *"fwmark 0x64"*"lookup 100"*) pr=1 ;; esac
case "$t" in *"10.10.10.10 dev lo"*) pt=1 ;; esac
case "$n" in *"meta mark set 0x00000064"*|*"meta mark set 0x64"*) pm=1 ;; esac
if [ "$m" -eq 1 ] && [ "$pr" = 1 ] && [ "$pt" = 1 ] && [ "$pm" = 1 ]; then echo PRESENT; else echo ABSENT; fi'
  setlive lab1.F2 "$PROBE_RESULT"

  probe 201 lab1.F3.live '
command -v tc >/dev/null 2>&1 || { echo ERROR; exit 0; }
q=$(tc qdisc show dev eth1 2>&1) || { echo ERROR; exit 0; }
case "$q" in
  *"qdisc netem"*"loss 100%"*) echo PRESENT ;;
  *"qdisc pfifo "*"limit 0p"*) echo PRESENT ;;
  *"qdisc "*) echo ABSENT ;;
  *) echo ERROR ;;
esac'
  setlive lab1.F3 "$PROBE_RESULT"

  # boot: the lab's re-arm unit on each box
  probe 202 lab1.boot202 "$(unit_snippet "$L1_UNIT" "$L1_SCRIPT")"
  merge lab1.F1 "$PROBE_RESULT"; merge lab1.F2 "$PROBE_RESULT"
  probe 201 lab1.boot201 "$(unit_snippet "$L1_UNIT" "$L1_SCRIPT")"
  merge lab1.F3 "$PROBE_RESULT"

  # E2E: the ticket symptom. PRESENT = at least one direction does not answer ping.
  local ab ba
  probe 201 lab1.e2e.ab 'command -v ping >/dev/null 2>&1 || { echo ERROR; exit 0; }
ping -c2 -W2 10.10.10.20 >/dev/null 2>&1; rc=$?
case "$rc" in 0) echo ABSENT ;; 1) echo PRESENT ;; *) echo ERROR ;; esac'
  ab="$PROBE_RESULT"
  probe 202 lab1.e2e.ba 'command -v ping >/dev/null 2>&1 || { echo ERROR; exit 0; }
ping -c2 -W2 10.10.10.10 >/dev/null 2>&1; rc=$?
case "$rc" in 0) echo ABSENT ;; 1) echo PRESENT ;; *) echo ERROR ;; esac'
  ba="$PROBE_RESULT"
  if [ "$ab" = ERROR ] || [ "$ba" = ERROR ]; then E2E[lab1]=ERROR
  elif [ "$ab" = PRESENT ] || [ "$ba" = PRESENT ]; then E2E[lab1]=PRESENT
  else E2E[lab1]=ABSENT; fi
}

# ---------------------------------------------------------------------------
# lab 2: CT 203 (A, server), CT 204 (B, client)
# ---------------------------------------------------------------------------
check_lab2() {
  CTOF[lab2.F1]=203; CTOF[lab2.F2]=204; CTOF[lab2.F3]="203+204"

  probe 203 lab2.F1.live '
v=$(cat /proc/sys/net/ipv4/ip_forward 2>/dev/null) || { echo ERROR; exit 0; }
case "$v" in 0) echo PRESENT ;; 1) echo ABSENT ;; *) echo ERROR ;; esac'
  setlive lab2.F1 "$PROBE_RESULT"
  probe 203 lab2.F1.boot "KEY=net.ipv4.ip_forward
${SYSCTL_EFF_SNIPPET}
case \"\$eff\" in 1) echo ABSENT ;; 0|\"\") echo PRESENT ;; *) echo ERROR ;; esac"
  merge lab2.F1 "$PROBE_RESULT"

  probe 204 lab2.F2.live '
ip link show tun0 >/dev/null 2>&1 || { echo ERROR; exit 0; }
r=$(ip -4 route show 172.16.10.0/24 2>&1) || { echo ERROR; exit 0; }
case "$r" in *"dev tun0"*) echo ABSENT ;; *) echo PRESENT ;; esac'
  setlive lab2.F2 "$PROBE_RESULT"
  # boot: an active (non-comment) source for the route in OpenVPN config or a network hook
  probe 204 lab2.F2.boot '
[ -r /etc/openvpn/client.conf ] || { echo ERROR; exit 0; }
hit=$(grep -E "^[[:space:]]*route[[:space:]]+172\.16\.10\.0[[:space:]]+255\.255\.255\.0([[:space:]]|\$)" /etc/openvpn/client.conf 2>/dev/null | head -n1)
if [ -n "$hit" ]; then echo ABSENT; else echo PRESENT; fi'
  merge lab2.F2 "$PROBE_RESULT"

  # F3 live: over the tunnel endpoints a small DF probe passes and a large one dies.
  probe 203 lab2.F3.live '
command -v ping >/dev/null 2>&1 || { echo ERROR; exit 0; }
m=$(cat /sys/class/net/tun0/mtu 2>/dev/null) || { echo ERROR; exit 0; }
case "$m" in ""|*[!0-9]*) echo ERROR; exit 0 ;; esac
[ "$m" -ge 68 ] && [ "$m" -le 9000 ] || { echo ERROR; exit 0; }
ping -c2 -W2 -M do -s 64 10.99.99.2 >/dev/null 2>&1; rc=$?
[ "$rc" -eq 0 ] || { echo ERROR; exit 0; }
ping -c2 -W3 -M do -s $((m - 28)) 10.99.99.2 >/dev/null 2>&1; rc=$?
case "$rc" in 0) echo ABSENT ;; 1) echo PRESENT ;; *) echo ERROR ;; esac'
  local l203="$PROBE_RESULT"
  probe 204 lab2.F3.live204 '
command -v ping >/dev/null 2>&1 || { echo ERROR; exit 0; }
m=$(cat /sys/class/net/tun0/mtu 2>/dev/null) || { echo ERROR; exit 0; }
case "$m" in ""|*[!0-9]*) echo ERROR; exit 0 ;; esac
[ "$m" -ge 68 ] && [ "$m" -le 9000 ] || { echo ERROR; exit 0; }
ping -c2 -W2 -M do -s 64 10.99.99.1 >/dev/null 2>&1; rc=$?
[ "$rc" -eq 0 ] || { echo ERROR; exit 0; }
ping -c2 -W3 -M do -s $((m - 28)) 10.99.99.1 >/dev/null 2>&1; rc=$?
case "$rc" in 0) echo ABSENT ;; 1) echo PRESENT ;; *) echo ERROR ;; esac'
  if [ "$l203" = ERROR ] || [ "$PROBE_RESULT" = ERROR ]; then setlive lab2.F3 ERROR
  elif [ "$l203" = PRESENT ] || [ "$PROBE_RESULT" = PRESENT ]; then setlive lab2.F3 PRESENT
  else setlive lab2.F3 ABSENT; fi
  # F3 boot: config armed on A, config armed on B, or the persisted carrier MTU on B
  probe 203 lab2.F3.bootA '
c=/etc/openvpn/server.conf
[ -r "$c" ] || { echo ERROR; exit 0; }
tm=$(awk "/^[[:space:]]*tun-mtu[[:space:]]/ {v=\$2} END {print v}" "$c") || { echo ERROR; exit 0; }
ms=$(awk "/^[[:space:]]*mssfix[[:space:]]/ {v=\$2} END {print v}" "$c") || { echo ERROR; exit 0; }
case "$tm" in "") tm=1500 ;; *[!0-9]*) echo ERROR; exit 0 ;; esac
case "$ms" in *[!0-9]*) echo ERROR; exit 0 ;; esac
if [ "$tm" -ge 1500 ] && [ "$ms" = "0" ]; then echo PRESENT; else echo ABSENT; fi'
  merge lab2.F3 "$PROBE_RESULT"
  probe 204 lab2.F3.bootB '
c=/etc/openvpn/client.conf
[ -r "$c" ] || { echo ERROR; exit 0; }
tm=$(awk "/^[[:space:]]*tun-mtu[[:space:]]/ {v=\$2} END {print v}" "$c") || { echo ERROR; exit 0; }
ms=$(awk "/^[[:space:]]*mssfix[[:space:]]/ {v=\$2} END {print v}" "$c") || { echo ERROR; exit 0; }
case "$tm" in "") tm=1500 ;; *[!0-9]*) echo ERROR; exit 0 ;; esac
case "$ms" in *[!0-9]*) echo ERROR; exit 0 ;; esac
f=1500
[ -e /etc/lab-vpn/eth1.mtu ] && { f=$(cat /etc/lab-vpn/eth1.mtu 2>/dev/null) || { echo ERROR; exit 0; }; }
case "$f" in ""|*[!0-9]*) echo ERROR; exit 0 ;; esac
if { [ "$tm" -ge 1500 ] && [ "$ms" = "0" ]; } || [ "$f" -lt 1500 ]; then echo PRESENT; else echo ABSENT; fi'
  merge lab2.F3 "$PROBE_RESULT"

  # E2E: LAN to LAN, large DF payload, from site A's namespace.
  probe 203 lab2.e2e '
command -v ping >/dev/null 2>&1 || { echo ERROR; exit 0; }
m=$(cat /sys/class/net/tun0/mtu 2>/dev/null) || { echo ERROR; exit 0; }
case "$m" in ""|*[!0-9]*) echo ERROR; exit 0 ;; esac
[ "$m" -ge 68 ] && [ "$m" -le 9000 ] || { echo ERROR; exit 0; }
ip netns list 2>/dev/null | grep -q "^site-a" || { echo ERROR; exit 0; }
nm=$(ip netns exec site-a ip -o link show 2>/dev/null | awk "\$2 !~ /^lo/ { for (i=1;i<=NF;i++) if (\$i==\"mtu\") print \$(i+1) }" | sort -n | head -n 1)
case "$nm" in ""|*[!0-9]*) echo ERROR; exit 0 ;; esac
[ "$nm" -lt "$m" ] && m=$nm
ip netns exec site-a ping -c2 -W3 -M do -s $((m - 28)) 172.16.20.100 >/dev/null 2>&1; rc=$?
case "$rc" in 0) echo ABSENT ;; 1) echo PRESENT ;; *) echo ERROR ;; esac'
  E2E[lab2]="$PROBE_RESULT"
}

# ---------------------------------------------------------------------------
# lab 3: dataset intact (no faults by design). Reported as F-less "DATA".
# ---------------------------------------------------------------------------
check_lab3() {
  probe 205 lab3.data "
command -v sha256sum >/dev/null 2>&1 || { echo ERROR; exit 0; }
a=\$(sha256sum /var/log/syslog 2>/dev/null | awk '{print \$1}')
b=\$(sha256sum /var/log/auth.log 2>/dev/null | awk '{print \$1}')
if [ \"\$a\" = \"$L3_SHA_SYSLOG\" ] && [ \"\$b\" = \"$L3_SHA_AUTH\" ] && [ -s /var/log/syslog.1.gz ]; then echo PRESENT; else echo ABSENT; fi"
  E2E[lab3]="$PROBE_RESULT"
}

# ---------------------------------------------------------------------------
# lab 4: CT 206 (A, dnsmasq), CT 207 (B, client)
# ---------------------------------------------------------------------------
check_lab4() {
  CTOF[lab4.F1]=206; CTOF[lab4.F2]=207; CTOF[lab4.F3]=206

  # F1: dnsmasq not serving the segment, OR a port-53 drop on eth1 still present.
  probe 206 lab4.F1.live '
command -v ss >/dev/null 2>&1 || { echo ERROR; exit 0; }
command -v iptables >/dev/null 2>&1 || { echo ERROR; exit 0; }
s=$(ss -H -uln 2>&1) || { echo ERROR; exit 0; }
r=$(iptables -S INPUT 2>&1) || { echo ERROR; exit 0; }
bound=0; drop=0
case "$s" in *"10.40.40.10:53"*) bound=1 ;; esac
d=$(printf "%s\n" "$r" | awk "/-i eth1/ && /--dport 53/ && /-j DROP/ {print 1; exit}")
[ "$d" = "1" ] && drop=1
if [ "$bound" = 0 ] || [ "$drop" = 1 ]; then echo PRESENT; else echo ABSENT; fi'
  setlive lab4.F1 "$PROBE_RESULT"
  probe 206 lab4.boot206 "$(unit_snippet "$L4_UNIT" "$L4_SCRIPT")"
  merge lab4.F1 "$PROBE_RESULT"; merge lab4.F3 "$PROBE_RESULT"
  # boot, from what dnsmasq will actually load after a restart/reboot
  probe 206 lab4.F1.conf '
ls /etc/dnsmasq.d >/dev/null 2>&1 || { echo ERROR; exit 0; }
set -o pipefail
files=$(find -L /etc/dnsmasq.d -maxdepth 1 -type f ! -name ".*" ! -name "*~" ! -name "#*#" ! -name "*.dpkg-dist" ! -name "*.dpkg-old" ! -name "*.dpkg-new" -print0 | sort -z | tr "\\0" "\\n") || { echo ERROR; exit 0; }
all=$({ while IFS= read -r f; do [ -n "$f" ] || continue; cat -- "$f" && printf "\\n" || echo "#CATFAIL"; done <<< "$files"; cat /etc/dnsmasq.conf || echo "#CATFAIL"; } 2>/dev/null) || { echo ERROR; exit 0; }
case "$all" in *"#CATFAIL"*) echo ERROR; exit 0 ;; esac
ind=$(printf "%s\n" "$all" | awk "/^[[:space:]]*(conf-file|addn-hosts|hostsdir)=/ {print 1; exit}")
[ "$ind" = "1" ] && { echo ERROR; exit 0; }
lo=$(printf "%s\n" "$all" | awk "/^[[:space:]]*listen-address=127\.0\.0\.1[[:space:]]*(#.*)?\$/ {print 1; exit}")
lab=$(printf "%s\n" "$all" | awk "/^[[:space:]]*interface=eth1[[:space:]]*(#.*)?\$/ {print 1; exit} /^[[:space:]]*listen-address=.*10\.40\.40\.10/ {print 1; exit}")
if [ "$lo" = "1" ] && [ "$lab" != "1" ]; then hit=1; else hit=""; fi
if [ "$hit" = "1" ]; then echo PRESENT; else echo ABSENT; fi'
  merge lab4.F1 "$PROBE_RESULT"
  probe 206 lab4.F3.conf '
ls /etc/dnsmasq.d >/dev/null 2>&1 || { echo ERROR; exit 0; }
set -o pipefail
files=$(find -L /etc/dnsmasq.d -maxdepth 1 -type f ! -name ".*" ! -name "*~" ! -name "#*#" ! -name "*.dpkg-dist" ! -name "*.dpkg-old" ! -name "*.dpkg-new" -print0 | sort -z | tr "\\0" "\\n") || { echo ERROR; exit 0; }
all=$({ while IFS= read -r f; do [ -n "$f" ] || continue; cat -- "$f" && printf "\\n" || echo "#CATFAIL"; done <<< "$files"; cat /etc/dnsmasq.conf || echo "#CATFAIL"; } 2>/dev/null) || { echo ERROR; exit 0; }
case "$all" in *"#CATFAIL"*) echo ERROR; exit 0 ;; esac
ind=$(printf "%s\n" "$all" | awk "/^[[:space:]]*(conf-file|addn-hosts|hostsdir)=/ {print 1; exit}")
[ "$ind" = "1" ] && { echo ERROR; exit 0; }
hit=$(printf "%s\n" "$all" | awk -F"[=,]" "/^[[:space:]]*host-record=controller-a\.plant\.northstar\.example,/ { if (\$3 != \"10.40.40.10\") {print 1; exit} } /^[[:space:]]*(local-ttl|neg-ttl)=/ { if (\$2+0 >= 600) {print 1; exit} }")
if [ "$hit" = "1" ]; then echo PRESENT; else echo ABSENT; fi'
  merge lab4.F3 "$PROBE_RESULT"

  # SAFETY (every mode): dnsmasq must never be reachable through the management side.
  probe 206 lab4.safety '
command -v ss >/dev/null 2>&1 || { echo ERROR; exit 0; }
u=$(ss -H -uln 2>/dev/null) || { echo ERROR; exit 0; }
t=$(ss -H -tln 2>/dev/null) || { echo ERROR; exit 0; }
bad=$(printf "%s\n%s\n" "$u" "$t" | awk "{ for (i=1;i<=NF;i++) if (\$i ~ /:(53)\$/) { if (\$i ~ /^(10\\.40\\.40\\.10|127\\.0\\.0\\.1):53\$/ || \$i ~ /^\\[::1\\]:53\$/ || \$i ~ /^\\[fe80:[0-9a-f:]*\\]%eth1:53\$/) next; print 1; exit } }")
mg=$(printf "%s\n%s\n" "$u" "$t" | awk "/192\\.168\\.10\\./ && /:(53|67)[[:space:]]/ {print 1; exit}")
if [ "$bad" = "1" ] || [ "$mg" = "1" ]; then echo PRESENT; else echo ABSENT; fi'
  if [ "$PROBE_RESULT" != "ABSENT" ]; then SAFETY_FAIL=1; err "CT 206: dnsmasq safety probe: $PROBE_RESULT (PRESENT = reachable via the management side)"; fi

  # F3: wrong answer for the controller, or an inflated TTL, asked of whatever is serving.
  probe 206 lab4.F3.live '
command -v dig >/dev/null 2>&1 || { echo ERROR; exit 0; }
srv=127.0.0.1
s=$(ss -H -uln 2>/dev/null)
case "$s" in *"10.40.40.10:53"*) srv=10.40.40.10 ;; esac
o=$(dig +noall +answer +time=2 +tries=1 @"$srv" controller-a.plant.northstar.example A 2>&1) || { echo ERROR; exit 0; }
n=$(printf "%s\n" "$o" | awk "\$4==\"A\" {c++} END {print c+0}")
[ "$n" -ge 1 ] || { echo ERROR; exit 0; }
bad=$(printf "%s\n" "$o" | awk "\$4==\"A\" { if (\$5 != \"10.40.40.10\" || \$2+0 >= 600) {print 1; exit} }")
if [ "$bad" = "1" ]; then echo PRESENT; else echo ABSENT; fi'
  setlive lab4.F3 "$PROBE_RESULT"

  # F2: an active /etc/hosts entry on the client that overrides DNS for the HMI name.
  probe 207 lab4.F2.live '
H="${HOSTSFILE:-/etc/hosts}"
[ -r "$H" ] || { echo ERROR; exit 0; }
bad=$(awk "/^[[:space:]]*#/ {next} { for (i=2;i<=NF;i++) if (\$i==\"hmi.plant.northstar.example\" && \$1!=\"10.40.40.50\") {print 1; exit} }" "$H")
if [ "$bad" = "1" ]; then echo PRESENT; else echo ABSENT; fi'
  setlive lab4.F2 "$PROBE_RESULT"
  probe 207 lab4.boot207 "$(unit_snippet "$L4_UNIT" "$L4_SCRIPT")"
  merge lab4.F2 "$PROBE_RESULT"

  # E2E: ordinary-tool view from the client: both names resolve as the binder says,
  # and the client still holds a DHCP lease in the pool.
  probe 207 lab4.e2e '
command -v timeout >/dev/null 2>&1 && command -v getent >/dev/null 2>&1 || { echo ERROR; exit 0; }
c=$(timeout 20 getent hosts controller-a.plant.northstar.example 2>/dev/null | awk "{print \$1; exit}")
h=$(timeout 20 getent hosts hmi.plant.northstar.example 2>/dev/null | awk "{print \$1; exit}")
l=$(ip -4 -o addr show dev eth1 2>&1) || { echo ERROR; exit 0; }
lease=0
case "$l" in *"inet 10.40.40.1"[0-4][0-9]/*|*"inet 10.40.40.150/"*|*"inet 10.40.40.100/"*) lease=1 ;; esac
if [ "$c" = "10.40.40.10" ] && [ "$h" = "10.40.40.50" ] && [ "$lease" = 1 ]; then echo ABSENT; else echo PRESENT; fi'
  E2E[lab4]="$PROBE_RESULT"
}

# ---------------------------------------------------------------------------
# mgmt path, from the host side, for every CT of the lab (read-only)
# ---------------------------------------------------------------------------
MGMT_FAIL=0
SAFETY_FAIL=0
check_mgmt() {
  local lab="$1" id mgmt
  case "$lab" in
    lab1) set -- "201 192.168.10.201" "202 192.168.10.202" ;;
    lab2) set -- "203 192.168.10.203" "204 192.168.10.204" ;;
    lab3) set -- "205 192.168.10.205" ;;
    lab4) set -- "206 192.168.10.206" "207 192.168.10.207" ;;
  esac
  local pair
  for pair in "$@"; do
    id="${pair% *}"; mgmt="${pair#* }"
    if ct_running "$id"; then
      assert_mgmt_intact "$id" "$mgmt" >/dev/null 2>&1 || { err "CT $id: mgmt path NOT intact"; MGMT_FAIL=1; }
    else
      err "CT $id is not running"; MGMT_FAIL=1
    fi
  done
}

# ---------------------------------------------------------------------------
# presentation and verdict
# ---------------------------------------------------------------------------
fword() { case "$1" in PRESENT) echo armed ;; ABSENT) echo fixed ;; *) echo ERR ;; esac; }
eword() { case "$1" in PRESENT) echo broken ;; ABSENT) echo working ;; *) echo ERR ;; esac; }

# verdict for one value under the expectation: 0 ok, 1 not
want() {
  case "$EXPECT" in
    armed) [ "$1" = "PRESENT" ] ;;
    fixed) [ "$1" = "ABSENT" ] ;;
    report) [ "$1" != "ERROR" ] ;;
  esac
}

RC=0
report_lab() {
  local lab="$1" f key lv bv line="" bad=0 w
  if [ "$lab" = "lab3" ]; then
    # dataset intact is the only "state": armed/fixed both mean "intact"
    if [ "${E2E[lab3]:-ERROR}" = "PRESENT" ]; then w="intact"; else bad=1; w="NOT intact / unreadable"; fi
    [ "${E2E[lab3]:-ERROR}" = "ERROR" ] && w="ERR"
    [ "$BRIEF" -eq 1 ] && echo "lab3 data=${w}" || printf '[lab3] dataset %s\n' "$w"
    [ "$bad" -eq 0 ] || [ "$EXPECT" = "report" ] || RC=1
    [ "${E2E[lab3]:-ERROR}" != "ERROR" ] || RC=1
    return
  fi
  local fl; eval "fl=\${FAULTS_OF_${lab}}"
  for f in $fl; do
    key="$lab.$f"; lv="${LIVE[$key]:-ERROR}"; bv="${BOOT[$key]:-ERROR}"
    if ! want "$lv" || ! want "$bv"; then bad=1; fi
    if [ "$BRIEF" -eq 1 ]; then
      if [ "$lv" = "$bv" ]; then line="$line $f=$(fword "$lv")"
      else line="$line $f=$(fword "$lv")/boot:$(fword "$bv")"; fi
    else
      printf '[%s] %s (CT %s)  live=%-6s boot=%-6s\n' "$lab" "$f" "${CTOF[$key]:-?}" "$(fword "$lv")" "$(fword "$bv")"
    fi
  done
  local ev="${E2E[$lab]:-ERROR}"
  want "$ev" || bad=1
  if [ "$BRIEF" -eq 1 ]; then echo "$lab${line} symptom=$(eword "$ev")"
  else printf '[%s] symptom: %s\n' "$lab" "$(eword "$ev")"; fi
  [ "$bad" -eq 0 ] || RC=1
}

run_lab() {
  local lab="$1"
  check_mgmt "$lab"
  "check_${lab}"
  report_lab "$lab"
}

if [ "$TARGET" = "all" ]; then labs="lab1 lab2 lab3 lab4"; else labs="$TARGET"; fi
for l in $labs; do run_lab "$l"; done

[ "$MGMT_FAIL" -eq 0 ] || RC=1
[ "$SAFETY_FAIL" -eq 0 ] || RC=1
if [ "$BRIEF" -eq 0 ]; then
  if [ "$RC" -eq 0 ]; then ok "verify ($EXPECT): all as expected"; else err "verify ($EXPECT): NOT as expected (see above; ERR = probe failed, treated as failure)"; fi
fi
exit "$RC"
