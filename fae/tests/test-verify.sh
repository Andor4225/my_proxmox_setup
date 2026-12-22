#!/bin/bash
# test-verify.sh - exercises fae/verify.sh against a FAKE pct on PATH, then proves
# the suite can fail by running it against deliberately broken copies (mutants) of
# verify.sh. Runs anywhere (no Proxmox, no containers). Exit 0 = suite green AND
# every mutant killed.
#
#   bash fae/tests/test-verify.sh
#
# How the fake works: it answers `pct status`, the mgmt reads of assert_mgmt_intact,
# and `pct exec <ct> -- bash -c '# probe:<label> ...'` by returning the contents of
# $STATE/<ct>/<label> (and exit code from <label>.rc). A probe with no fixture file
# exits 1, like a real pct failure. Every call is logged so the test can prove the
# fake was actually reached (a test that never touches the fake proves nothing).
# shellcheck disable=SC2016
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FAE="$(cd "$HERE/.." && pwd)"
T="$(mktemp -d)" || exit 2
trap 'rm -rf "$T"' EXIT

mkdir -p "$T/bin"
cat > "$T/bin/pct" <<'FAKE'
#!/bin/bash
# fake pct for test-verify.sh
echo "$*" >> "$FAKE_CALLS"
cmd="${1:-}"; id="${2:-}"
case "$cmd" in
  status)
    [ -e "$FAKE_STATE/$id/stopped" ] && { echo "status: stopped"; exit 0; }
    echo "status: running"; exit 0 ;;
  exec)
    shift 2; [ "${1:-}" = "--" ] && shift
    if [ "${1:-}" = "bash" ] && [ "${2:-}" = "-c" ]; then
      label="$(printf '%s\n' "$3" | sed -n '1s/^# probe://p')"
      f="$FAKE_STATE/$id/$label"
      [ -e "$f" ] || { echo "fake pct: no fixture for $id/$label" >&2; exit 1; }
      [ -e "$f.rc" ] && rc="$(cat "$f.rc")" || rc=0
      cat "$f"
      exit "$rc"
    fi
    if [ "$*" = "ip -4 addr show dev eth0" ]; then
      [ -e "$FAKE_STATE/$id/no-mgmt-addr" ] && { echo "    inet 192.168.10.99/24 scope global eth0"; exit 0; }
      echo "    inet 192.168.10.$id/24 brd 192.168.10.255 scope global eth0"; exit 0
    fi
    if [ "$*" = "ip -4 route show default" ]; then
      [ -e "$FAKE_STATE/$id/no-default" ] && exit 0
      echo "default via 192.168.10.1 dev eth0"; exit 0
    fi
    exit 1 ;;
  *) exit 1 ;;
esac
FAKE
chmod +x "$T/bin/pct"

# Recording pct: dumps every probe snippet to $SNIPS/<label>.sh and answers ERROR, so the
# snippets themselves can be executed locally against fixtures (see run_snippets).
cat > "$T/bin/pct-record" <<'REC'
#!/bin/bash
case "$1" in
  status) echo "status: running" ;;
  exec) shift 2; shift
        if [ "$1" = bash ]; then
          lbl="$(printf '%s\n' "$3" | sed -n '1s/^# probe://p')"
          printf '%s\n' "$3" > "$SNIPS/$lbl.sh"; echo ERROR
        fi ;;
esac
REC
chmod +x "$T/bin/pct-record"

# ct label armed fixed      (E2E "PRESENT" = symptom reproduces; lab3 data intact in both)
FIXTURE='
202 lab1.F1.live PRESENT ABSENT
202 lab1.F2.live PRESENT ABSENT
201 lab1.F3.live PRESENT ABSENT
202 lab1.boot202 PRESENT ABSENT
201 lab1.boot201 PRESENT ABSENT
201 lab1.e2e.ab  PRESENT ABSENT
202 lab1.e2e.ba  PRESENT ABSENT
203 lab2.F1.live PRESENT ABSENT
203 lab2.F1.boot PRESENT ABSENT
204 lab2.F2.live PRESENT ABSENT
204 lab2.F2.boot PRESENT ABSENT
203 lab2.F3.live PRESENT ABSENT
203 lab2.F3.bootA PRESENT ABSENT
204 lab2.F3.live204 PRESENT ABSENT
206 lab4.safety ABSENT ABSENT
204 lab2.F3.bootB PRESENT ABSENT
203 lab2.e2e     PRESENT ABSENT
205 lab3.data    PRESENT PRESENT
206 lab4.F1.live PRESENT ABSENT
206 lab4.boot206 PRESENT ABSENT
206 lab4.F3.live PRESENT ABSENT
206 lab4.F1.conf PRESENT ABSENT
206 lab4.F3.conf PRESENT ABSENT
207 lab4.F2.live PRESENT ABSENT
207 lab4.boot207 PRESENT ABSENT
207 lab4.e2e     PRESENT ABSENT
'

# mkstate <dir> <armed|fixed>
mkstate() {
  local d="$1" mode="$2" ct label a f
  rm -rf "$d"; mkdir -p "$d"
  while read -r ct label a f; do
    [ -n "${ct:-}" ] || continue
    mkdir -p "$d/$ct"
    if [ "$mode" = armed ]; then printf '%s\n' "$a" > "$d/$ct/$label"; else printf '%s\n' "$f" > "$d/$ct/$label"; fi
  done <<< "$FIXTURE"
}

FAILS=0; CHECKS=0
# expect_rc <desc> <want: zero|nonzero> <verify.sh dir> <state> <args...>
expect_rc() {
  local desc="$1" want="$2" vdir="$3" state="$4" rc; shift 4
  : > "$T/calls.log"
  PATH="$T/bin:$PATH" FAKE_STATE="$state" FAKE_CALLS="$T/calls.log" bash "$vdir/verify.sh" "$@" >"$T/out.txt" 2>&1; rc=$?
  CHECKS=$((CHECKS + 1))
  if { [ "$want" = zero ] && [ "$rc" -eq 0 ]; } || { [ "$want" = nonzero ] && [ "$rc" -ne 0 ]; }; then return 0; fi
  FAILS=$((FAILS + 1)); [ "${QUIET:-0}" = 1 ] || echo "  FAIL: $desc (rc=$rc, wanted $want)"
}
out_has() { grep -q -- "$1" "$T/out.txt"; }

# run_suite <verify dir>  (sets FAILS)
run_suite() {
  local v="$1" S="$T/state" B="$T/bad"
  FAILS=0; CHECKS=0

  mkstate "$S" armed
  expect_rc "armed fixture, --expect armed"            zero    "$v" "$S" all --expect armed
  expect_rc "armed fixture, --expect fixed must fail"  nonzero "$v" "$S" lab1 --expect fixed
  expect_rc "armed fixture, --expect fixed (all)"      nonzero "$v" "$S" all --expect fixed
  # the fake must really have been reached: every lab ran its probes through it
  CHECKS=$((CHECKS + 1))
  if [ "$(grep -c 'probe:' "$T/calls.log")" -lt 10 ]; then FAILS=$((FAILS + 1)); [ "${QUIET:-0}" = 1 ] || echo "  FAIL: fake pct was not reached by the probes"; fi

  mkstate "$S" fixed
  expect_rc "fixed fixture, --expect fixed"            zero    "$v" "$S" all --expect fixed
  expect_rc "fixed fixture, --expect armed must fail"  nonzero "$v" "$S" lab2 --expect armed
  expect_rc "report mode never demands a state"        zero    "$v" "$S" all --expect report

  # one fault remains live (lab1 F2) -> fixed must fail, and it must name F2
  rm -rf "$B"; cp -r "$S" "$B"; echo PRESENT > "$B/202/lab1.F2.live"
  expect_rc "one fault still live -> fixed fails"      nonzero "$v" "$B" lab1 --expect fixed
  CHECKS=$((CHECKS + 1)); out_has 'F2 .*live=armed' || { FAILS=$((FAILS + 1)); [ "${QUIET:-0}" = 1 ] || echo "  FAIL: output did not flag F2 as armed"; }

  # fixed live but re-arm path still enabled -> fix is not persistent
  rm -rf "$B"; cp -r "$S" "$B"; echo PRESENT > "$B/206/lab4.boot206"
  expect_rc "boot re-arm still enabled -> fixed fails" nonzero "$v" "$B" lab4 --expect fixed

  # dnsmasq config on disk still faulted although the unit is gone
  rm -rf "$B"; cp -r "$S" "$B"; echo PRESENT > "$B/206/lab4.F3.conf"
  expect_rc "dnsmasq conf still faulted -> fixed fails" nonzero "$v" "$B" lab4 --expect fixed

  # the mirrored lab2 probe from the client side still sees the fault
  rm -rf "$B"; cp -r "$S" "$B"; echo PRESENT > "$B/204/lab2.F3.live204"
  expect_rc "client-side tunnel probe still armed -> fixed fails" nonzero "$v" "$B" lab2 --expect fixed
  # SAFETY: dnsmasq reachable on the management side fails verify in EVERY mode
  rm -rf "$B"; cp -r "$S" "$B"; echo PRESENT > "$B/206/lab4.safety"
  expect_rc "dnsmasq exposed on mgmt side (report mode)" nonzero "$v" "$B" lab4 --expect report
  mkstate "$B" armed; echo PRESENT > "$B/206/lab4.safety"
  expect_rc "dnsmasq exposed on mgmt side (armed mode)"  nonzero "$v" "$B" lab4 --expect armed

  # symptom still reproduces although every structural probe says fixed
  rm -rf "$B"; cp -r "$S" "$B"; echo PRESENT > "$B/203/lab2.e2e"
  expect_rc "symptom persists -> fixed fails"          nonzero "$v" "$B" lab2 --expect fixed

  # fail closed: pct failure on a probe (rc 1) must never read as fixed or armed
  rm -rf "$B"; cp -r "$S" "$B"; echo 1 > "$B/204/lab2.F2.live.rc"
  expect_rc "probe rc!=0 under --expect fixed"         nonzero "$v" "$B" lab2 --expect fixed
  expect_rc "probe rc!=0 under --expect report"        nonzero "$v" "$B" lab2 --expect report
  mkstate "$B" armed; echo 1 > "$B/201/lab1.F3.live.rc"
  expect_rc "probe rc!=0 under --expect armed"         nonzero "$v" "$B" lab1 --expect armed
  # garbage answer
  rm -rf "$B"; cp -r "$S" "$B"; echo "bash: tc: command not found" > "$B/201/lab1.F3.live"
  expect_rc "garbage probe answer under --expect fixed" nonzero "$v" "$B" lab1 --expect fixed
  # empty answer with rc 0 (a snippet that printed nothing)
  rm -rf "$B"; cp -r "$S" "$B"; : > "$B/201/lab1.F3.live"
  expect_rc "empty probe answer under --expect fixed"  nonzero "$v" "$B" lab1 --expect fixed
  # missing fixture (fake pct exits 1, as a dead pct would)
  rm -rf "$B"; cp -r "$S" "$B"; rm -f "$B/207/lab4.F2.live"
  expect_rc "missing probe under --expect fixed"       nonzero "$v" "$B" lab4 --expect fixed
  # stopped container
  rm -rf "$B"; cp -r "$S" "$B"; touch "$B/205/stopped"
  expect_rc "stopped CT"                               nonzero "$v" "$B" lab3 --expect fixed

  # mgmt path broken: independent of the fault expectation
  rm -rf "$B"; cp -r "$S" "$B"; touch "$B/202/no-default"
  expect_rc "mgmt default route missing"               nonzero "$v" "$B" lab1 --expect fixed
  rm -rf "$B"; cp -r "$S" "$B"; touch "$B/204/no-mgmt-addr"
  expect_rc "mgmt address wrong"                       nonzero "$v" "$B" lab2 --expect report

  # no pct at all on PATH: must fail, not pass
  : > "$T/calls.log"
  CHECKS=$((CHECKS + 1))
  if env -i PATH=/nonexistent /bin/bash "$v/verify.sh" lab1 --expect fixed >/dev/null 2>&1; then
    FAILS=$((FAILS + 1)); [ "${QUIET:-0}" = 1 ] || echo "  FAIL: verify passed with no pct available"
  fi

  expect_rc "usage error"                              nonzero "$v" "$S" bogus
  run_snippets "$v"
}

# snip_is <desc> <want> <snippet file> [env assignments...]
snip_is() {
  local desc="$1" want="$2" f="$3" got; shift 3
  got="$(env "$@" bash "$f" 2>/dev/null | tail -n 1)"
  CHECKS=$((CHECKS + 1))
  [ "$got" = "$want" ] || { FAILS=$((FAILS + 1)); [ "${QUIET:-0}" = 1 ] || echo "  FAIL: snippet $desc (got '$got', wanted $want)"; }
}

# Execute the real probe snippets locally against fixture files / tool shims.
run_snippets() {
  local v="$1" SN="$T/snips" D="$T/fx"
  rm -rf "$SN" "$D"; mkdir -p "$SN" "$D/sd" "$D/shim"
  mkdir -p "$T/rec"; cp "$T/bin/pct-record" "$T/rec/pct"
  PATH="$T/rec:$PATH" SNIPS="$SN" bash "$v/verify.sh" all >/dev/null 2>&1
  # ip_forward at boot = last assignment in basename order, then sysctl.conf
  printf 'net.ipv4.ip_forward = 1\n' > "$D/sd/99-lab-vpn.conf"
  printf '# tuning\nnet.ipv4.ip_forward = 0\n' > "$D/sd/99-zz-lab-tuning.conf"
  snip_is "ip_forward: later drop-in wins (0)"   PRESENT "$SN/lab2.F1.boot.sh" SD="$D/sd"
  printf -- '-net/ipv4/ip_forward = 0\n' > "$D/sd/99-yy.conf"
  snip_is "ip_forward: slash + ignore-error spelling is read" PRESENT "$SN/lab2.F1.boot.sh" SD="$D/sd"
  rm -f "$D/sd/99-yy.conf"
  rm -f "$D/sd/99-zz-lab-tuning.conf"
  snip_is "ip_forward: only the 1 remains"       ABSENT  "$SN/lab2.F1.boot.sh" SD="$D/sd"
  printf 'net.ipv4.ip_forward=0\n' > "$D/sc"
  snip_is "ip_forward: bare sysctl.conf is not read at boot" ABSENT "$SN/lab2.F1.boot.sh" SD="$D/sd"
  ln -s "$D/sc" "$D/sd/99-sysctl.conf"
  snip_is "ip_forward: sysctl.conf via symlink, in name order" PRESENT "$SN/lab2.F1.boot.sh" SD="$D/sd"
  rm -f "$D/sd/99-sysctl.conf"
  # hosts override for the HMI name
  printf '127.0.0.1 localhost\n10.40.40.199\thmi.plant.northstar.example\thmi\n' > "$D/h1"
  snip_is "hosts: wrong static entry"            PRESENT "$SN/lab4.F2.live.sh" HOSTSFILE="$D/h1"
  printf '127.0.0.1 localhost\n10.40.40.50 hmi.plant.northstar.example\n' > "$D/h2"
  snip_is "hosts: correct static entry is fine"  ABSENT  "$SN/lab4.F2.live.sh" HOSTSFILE="$D/h2"
  printf '127.0.0.1 localhost\n# 10.40.40.199 hmi.plant.northstar.example\n' > "$D/h3"
  snip_is "hosts: commented entry is fine"       ABSENT  "$SN/lab4.F2.live.sh" HOSTSFILE="$D/h3"
  # dnsmasq on-disk config probes read /etc/dnsmasq*; run them in a private root via a sed'd copy
  mkdir -p "$D/dns"
  sed "s#/etc/dnsmasq#$D/dns/dnsmasq#g" "$SN/lab4.F3.conf.sh" > "$D/f3.sh"; sed "s#/etc/dnsmasq#$D/dns/dnsmasq#g" "$SN/lab4.F1.conf.sh" > "$D/f1.sh"
  mkdir -p "$D/dns/dnsmasq.d"; : > "$D/dns/dnsmasq.conf"
  printf 'host-record=controller-a.plant.northstar.example,10.40.40.77\n' > "$D/dns/dnsmasq.d/20.conf"
  snip_is "dnsmasq: wrong controller record"   PRESENT "$D/f3.sh"
  printf 'host-record=controller-a.plant.northstar.example,10.40.40.10\nlocal-ttl=3600\n' > "$D/dns/dnsmasq.d/20.conf"
  snip_is "dnsmasq: inflated ttl"              PRESENT "$D/f3.sh"
  printf 'host-record=controller-a.plant.northstar.example,10.40.40.10\n' > "$D/dns/dnsmasq.d/20.conf"
  snip_is "dnsmasq: record + ttl fine"         ABSENT  "$D/f3.sh"
  printf 'listen-address=127.0.0.1\n' > "$D/dns/dnsmasq.d/10.conf"
  snip_is "dnsmasq: loopback-only binding"     PRESENT "$D/f1.sh"
  printf '#interface=eth1\ninterface=eth1\n' > "$D/dns/dnsmasq.d/10.conf"
  snip_is "dnsmasq: normal binding"            ABSENT  "$D/f1.sh"
  # backups in the conf dir are loaded by dnsmasq too
  printf 'host-record=controller-a.plant.northstar.example,10.40.40.10\n' > "$D/dns/dnsmasq.d/20.conf"
  printf 'host-record=controller-a.plant.northstar.example,10.40.40.77\n' > "$D/dns/dnsmasq.d/20.conf.bak"
  snip_is "dnsmasq: stale .bak record still loaded" PRESENT "$D/f3.sh"
  rm -f "$D/dns/dnsmasq.d/20.conf.bak"
  # tun-mtu absent means OpenVPN default 1500, the faulted value
  mkdir -p "$D/ovpn"; printf 'dev tun\nmssfix 0\n' > "$D/ovpn/server.conf"
  sed "s#/etc/openvpn#$D/ovpn#g" "$SN/lab2.F3.bootA.sh" > "$D/ba.sh"
  snip_is "openvpn: absent tun-mtu + mssfix 0 is armed" PRESENT "$D/ba.sh"
  printf 'dev tun\nmssfix 0\ntun-mtu 1300\n' > "$D/ovpn/server.conf"
  snip_is "openvpn: tun-mtu 1300 is fixed"              ABSENT  "$D/ba.sh"
  # ---- lab2 probes must be fail-closed: ping rc 0 fixed, 1 broken, anything else ERROR ----
  mkdir -p "$D/p"; printf '1300\n' > "$D/tunmtu"
  for lbl in lab2.F3.live lab2.F3.live204 lab2.e2e; do
    [ -f "$SN/$lbl.sh" ] && sed "s#/sys/class/net/tun0/mtu#$D/tunmtu#g" "$SN/$lbl.sh" > "$D/p/$lbl.sh" || : > "$D/p/$lbl.sh"
  done
  printf '#!/bin/bash\ncase "$1 $2" in "netns list") echo site-a ;; "netns exec") shift 3; exec "$@" ;; *) echo "2: veth0@if3: <UP> mtu 1500 qdisc noqueue"; echo "1: lo: <LOOPBACK> mtu 65536" ;; esac\n' > "$D/shim/ip"
  chmod +x "$D/shim/ip"
  # a ping that answers: small ok, big per $PINGBIG
  printf '#!/bin/bash\nfor a in "$@"; do [ "$a" = 64 ] && exit "${PINGSMALL:-0}"; done\nexit "${PINGBIG:-0}"\n' > "$D/shim/ping"; chmod +x "$D/shim/ping"
  for lbl in lab2.F3.live lab2.F3.live204 lab2.e2e; do
    snip_is "$lbl: big ping answers -> fixed"        ABSENT  "$D/p/$lbl.sh" PATH="$D/shim:$PATH" PINGBIG=0
    snip_is "$lbl: big ping lost (rc1) -> broken"    PRESENT "$D/p/$lbl.sh" PATH="$D/shim:$PATH" PINGBIG=1
    snip_is "$lbl: ping usage error (rc2) -> ERROR"  ERROR   "$D/p/$lbl.sh" PATH="$D/shim:$PATH" PINGBIG=2
    snip_is "$lbl: ping missing (rc127) -> ERROR"    ERROR   "$D/p/$lbl.sh" PATH="$D/shim:$PATH" PINGBIG=127
  done
  printf '12\n' > "$D/tunmtu"
  snip_is "lab2.F3.live: absurd tun mtu -> ERROR"   ERROR   "$D/p/lab2.F3.live.sh" PATH="$D/shim:$PATH"
  printf '1500\r\n' > "$D/tunmtu"
  snip_is "lab2.F3.live: CRLF tun mtu -> ERROR"     ERROR   "$D/p/lab2.F3.live.sh" PATH="$D/shim:$PATH"
  # shellcheck disable=SC2043
  for lbl in lab1.e2e.ab; do
    cp "$SN/$lbl.sh" "$D/p/$lbl.sh" 2>/dev/null || : > "$D/p/$lbl.sh"
    snip_is "$lbl: answers -> working"          ABSENT  "$D/p/$lbl.sh" PATH="$D/shim:$PATH" PINGBIG=0 PINGSMALL=0
    snip_is "$lbl: ping rc2 -> ERROR"           ERROR   "$D/p/$lbl.sh" PATH="$D/shim:$PATH" PINGBIG=2
  done
  # ---- boot probes: non-numeric tun-mtu (CRLF) is ERROR, never fixed; indented directive counts ----
  printf 'dev tun\r\nmssfix 0\r\ntun-mtu 1500\r\n' > "$D/ovpn/server.conf"
  snip_is "openvpn: CRLF config -> ERROR"           ERROR   "$D/ba.sh"
  printf 'dev tun\n  mssfix 0\n  tun-mtu 1500\n' > "$D/ovpn/server.conf"
  snip_is "openvpn: indented directives are read"   PRESENT "$D/ba.sh"
  printf 'dev tun\nmssfix 0\ntun-mtu 1500\r\n' > "$D/ovpn/server.conf"
  snip_is "openvpn: CR only on tun-mtu -> ERROR"        ERROR   "$D/ba.sh"
  printf 'dev tun\nmssfix 0\r\n' > "$D/ovpn/server.conf"
  snip_is "openvpn: CRLF mssfix, no tun-mtu -> ERROR"  ERROR   "$D/ba.sh"
  printf 'dev tun\nmssfix 0abc\n' > "$D/ovpn/server.conf"
  snip_is "openvpn: mssfix 0abc -> ERROR"               ERROR   "$D/ba.sh"
  # ---- dnsmasq conf-dir: a file without a trailing newline must not swallow the next one ----
  rm -f "$D/dns/dnsmasq.d/"*
  printf '# no newline at end' > "$D/dns/dnsmasq.d/15.conf"
  printf 'host-record=controller-a.plant.northstar.example,10.40.40.77\n' > "$D/dns/dnsmasq.d/20.conf"
  snip_is "dnsmasq: no-newline file does not hide the next" PRESENT "$D/f3.sh"
  rm -f "$D/dns/dnsmasq.d/20.conf"
  printf 'listen-address=127.0.0.1\n' > "$D/dns/dnsmasq.d/20.conf"
  snip_is "dnsmasq: no-newline file does not hide a loopback binding" PRESENT "$D/f1.sh"
  rm -f "$D/dns/dnsmasq.d/15.conf" "$D/dns/dnsmasq.d/20.conf"
  printf 'host-record=controller-a.plant.northstar.example,10.40.40.10\n' > "$D/dns/dnsmasq.d/20.conf"
  # ---- dnsmasq conf-dir: symlinked and space-named files are loaded by dnsmasq too ----
  mkdir -p "$D/elsewhere"
  printf 'host-record=controller-a.plant.northstar.example,10.40.40.77\n' > "$D/elsewhere/real"
  ln -sf "$D/elsewhere/real" "$D/dns/dnsmasq.d/30-link.conf"
  snip_is "dnsmasq: symlinked bad record is seen"   PRESENT "$D/f3.sh"
  rm -f "$D/dns/dnsmasq.d/30-link.conf"
  printf 'host-record=controller-a.plant.northstar.example,10.40.40.77\n' > "$D/dns/dnsmasq.d/40 spaced.conf"
  snip_is "dnsmasq: space-named bad record is seen" PRESENT "$D/f3.sh"
  rm -f "$D/dns/dnsmasq.d/40 spaced.conf"
  printf 'addn-hosts=/somewhere/else\n' > "$D/dns/dnsmasq.d/50.conf"
  snip_is "dnsmasq: an indirection we cannot read -> ERROR" ERROR "$D/f3.sh"
  rm -f "$D/dns/dnsmasq.d/50.conf"
  printf 'listen-address=127.0.0.1   # restricted\n' > "$D/dns/dnsmasq.d/10.conf"
  snip_is "dnsmasq: trailing comment still loopback-only" PRESENT "$D/f1.sh"
  printf 'interface=eth1\nlisten-address=127.0.0.1\n' > "$D/dns/dnsmasq.d/10.conf"
  snip_is "dnsmasq: interface + loopback listen is the union (serves lab)" ABSENT "$D/f1.sh"
  printf '#interface=eth1\ninterface=eth1\n' > "$D/dns/dnsmasq.d/10.conf"
  # ---- lab4 safety probe (nothing of dnsmasq may be reachable via the mgmt side) ----
  [ -f "$SN/lab4.safety.sh" ] && cp "$SN/lab4.safety.sh" "$D/safe.sh" || : > "$D/safe.sh"
  for line in 'UNCONN 0 0 10.40.40.10:53 0.0.0.0:*|ABSENT' 'UNCONN 0 0 127.0.0.1:53 0.0.0.0:*|ABSENT' 'UNCONN 0 0 0.0.0.0:67 0.0.0.0:*|ABSENT' \
              'UNCONN 0 0 [::1]:53 [::]:*|ABSENT' 'UNCONN 0 0 [fe80::1]%eth1:53 [::]:*|ABSENT' 'UNCONN 0 0 [fe80::1]%eth0:53 [::]:*|PRESENT' 'UNCONN 0 0 [2001:db8::1]:53 [::]:*|PRESENT' \
              'UNCONN 0 0 192.168.10.206:53 0.0.0.0:*|PRESENT' 'UNCONN 0 0 0.0.0.0:53 0.0.0.0:*|PRESENT' 'UNCONN 0 0 *:53 *:*|PRESENT' 'UNCONN 0 0 [::]:53 [::]:*|PRESENT'; do
    printf '#!/bin/bash\nfor a in "$@"; do case "$a" in -tlnH|-ulnH|-H) :;; esac; done\necho "%s"\n' "${line%|*}" > "$D/shim/ss"; chmod +x "$D/shim/ss"
    snip_is "safety: ${line%|*}" "${line#*|}" "$D/safe.sh" PATH="$D/shim:$PATH"
  done
  # qdisc on the lab interface: only a drop-everything qdisc counts (pfifo_fast must not)
  local q expect
  while IFS='|' read -r expect q; do
    printf '#!/bin/bash\necho "%s"\n' "$q" > "$D/shim/tc"; chmod +x "$D/shim/tc"
    snip_is "tc: $q" "$expect" "$SN/lab1.F3.live.sh" PATH="$D/shim:$PATH"
  done <<'Q'
PRESENT|qdisc netem 8001: root refcnt 2 limit 1000 loss 100%
PRESENT|qdisc pfifo 8001: root refcnt 2 limit 0p
ABSENT|qdisc noqueue 0: root refcnt 2
ABSENT|qdisc pfifo_fast 0: root refcnt 2 bands 3 priomap 1 2 2 2
ABSENT|qdisc netem 8001: root refcnt 2 limit 1000 delay 10ms
Q
}

echo "== real verify.sh =="
run_suite "$FAE"
echo "   checks=$CHECKS failed=$FAILS"
REAL_FAILS=$FAILS

# --- falsification: break the check, watch the suite go red --------------------------
echo "== mutants (each MUST be killed, i.e. make the suite fail) =="
SURVIVORS=0
mutate() {
  local name="$1" from="$2" to="$3" d="$T/mut-$1"
  rm -rf "$d"; mkdir -p "$d/lib"; cp "$FAE/lib/common.sh" "$d/lib/"
  python3 -I - "$FAE/verify.sh" "$d/verify.sh" "$from" "$to" <<'PY' || { echo "   mutant $name: pattern not found (test is stale)"; SURVIVORS=$((SURVIVORS + 1)); return; }
import sys
src, dst, a, b = sys.argv[1:5]
s = open(src).read()
if a not in s: sys.exit(1)
open(dst, "w").write(s.replace(a, b, 1))
PY
  QUIET=1 run_suite "$d"
  if [ "$FAILS" -gt 0 ]; then echo "   mutant $name: killed ($FAILS failing checks)"
  else echo "   mutant $name: SURVIVED - the suite cannot see this bug"; SURVIVORS=$((SURVIVORS + 1)); fi
}
mutate error-passes-armed   'armed) [ "$1" = "PRESENT" ] ;;' 'armed) [ "$1" != "ABSENT" ] ;;'
mutate error-passes-fixed   'fixed) [ "$1" = "ABSENT" ] ;;'  'fixed) [ "$1" != "PRESENT" ] ;;'
mutate probe-fails-open     '  PROBE_RESULT=ERROR
  assert_safe_ctid' '  PROBE_RESULT=ABSENT
  assert_safe_ctid'
mutate rc-ignored           '[ "$rc" -eq 0 ] || return 0' ': '
mutate garbage-accepted     'case "$tok" in PRESENT|ABSENT) PROBE_RESULT="$tok" ;; esac' 'PROBE_RESULT="${tok:-ABSENT}"'
mutate sysctl-first-wins    '[ -n "$v" ] && eff="$v"' '[ -n "$v" ] && [ -z "$eff" ] && eff="$v"'
mutate hosts-ignores-ip     '\$1!=\"10.40.40.50\")' '1)'
mutate qdisc-any-pfifo      '*"qdisc pfifo "*"limit 0p"*) echo PRESENT ;;' '*"qdisc pfifo"*) echo PRESENT ;;'
mutate tunmtu-default-zero   'case "$tm" in "") tm=1500 ;;' 'case "$tm" in "") tm=0 ;;'
mutate ping-rc-any-is-broken '1) echo PRESENT ;; *) echo ERROR ;; esac' '*) echo PRESENT ;; esac'
mutate safety-ignored       '[ "$SAFETY_FAIL" -eq 0 ] || RC=1' ': '
mutate crlf-tunmtu-is-zero  '*[!0-9]*) echo ERROR; exit 0 ;; esac
case "$ms" in' '*[!0-9]*) tm=0 ;; esac
case "$ms" in'
mutate mssfix-prefix-glob   'case "$ms" in *[!0-9]*) echo ERROR; exit 0 ;; esac' 'case "$ms" in ""|0|[0-9]*) : ;; *) echo ERROR; exit 0 ;; esac'
mutate conf-no-newline      'cat -- "$f" && printf "\\n" || echo "#CATFAIL"' 'cat -- "$f" || echo "#CATFAIL"'
mutate mgmt-ignored         '[ "$MGMT_FAIL" -eq 0 ] || RC=1' ': '
mutate boot-ignored         'if ! want "$lv" || ! want "$bv"; then bad=1; fi' 'if ! want "$lv"; then bad=1; fi'
mutate symptom-ignored      '  want "$ev" || bad=1' '  : '

echo "== summary =="
if [ "$REAL_FAILS" -eq 0 ] && [ "$SURVIVORS" -eq 0 ]; then echo "PASS: suite green, all mutants killed"; exit 0; fi
echo "FAIL: real-suite failures=$REAL_FAILS surviving mutants=$SURVIVORS"; exit 1
