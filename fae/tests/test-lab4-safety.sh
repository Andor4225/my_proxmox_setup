#!/bin/bash
# test-lab4-safety.sh - static proof that lab4's dnsmasq configs cannot put DNS or DHCP on
# eth0 (vmbr0 = the house LAN) in any state: baseline, armed, or the plausible learner edits
# of the armed file. A mutant (armed file without its eth0 exclusions) must make it fail.
#   bash fae/tests/test-lab4-safety.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; FAE="$(cd "$HERE/.." && pwd)"
T="$(mktemp -d)" || exit 2; trap 'rm -rf "$T"' EXIT

heredoc() { # <file> <marker>  -> body between 'cat > "$CONF_SERVICE" << MARKER' and MARKER
  awk -v m="$2" '$0 ~ ("<< " m "$") {f=1; next} $0 == m {f=0} f' "$1"
}
# check_conf <name> <file>: eth0 exclusions + binding hygiene
check_conf() {
  local name="$1" f="$2" bad=0 l
  grep -qE '^except-interface=\$\{MGMT_IF\}$' "$f" || { echo "FAIL[$name]: no except-interface=eth0"; bad=1; }
  grep -qE '^no-dhcp-interface=\$\{MGMT_IF\}$' "$f" || { echo "FAIL[$name]: no no-dhcp-interface=eth0"; bad=1; }
  grep -qE '^bind-interfaces$' "$f" || { echo "FAIL[$name]: no bind-interfaces"; bad=1; }
  while IFS= read -r l; do
    case "$l" in
      interface=*) [ "$l" = 'interface=${LAB_IF}' ] || { echo "FAIL[$name]: foreign interface line: $l"; bad=1; } ;;
      listen-address=*) [ "$l" = 'listen-address=127.0.0.1' ] || { echo "FAIL[$name]: foreign listen-address: $l"; bad=1; } ;;
      dhcp-range=*) case "$l" in dhcp-range='${POOL_START},${POOL_END}'*|dhcp-range=10.40.40.1[0-5]0,10.40.40.150,*|dhcp-range=10.40.40.100,10.40.40.150,*) : ;; *) echo "FAIL[$name]: dhcp-range outside the lab pool: $l"; bad=1 ;; esac ;;
    esac
  done < <(grep -vE '^[[:space:]]*(#|$)' "$f")
  return $bad
}

run_all() { # <break.sh> <setup.sh>
  local brk="$1" stp="$2" rc=0
  heredoc "$brk" FAULT1_SERVICE > "$T/armed.conf"
  heredoc "$stp" EOF | awk '/^# lab4-name-resolution :: dnsmasq service/ {f=1} f' > "$T/base.conf"
  [ -s "$T/armed.conf" ] || { echo "FAIL: could not extract the armed config"; return 1; }
  [ -s "$T/base.conf" ]  || { echo "FAIL: could not extract the baseline config"; return 1; }
  check_conf armed "$T/armed.conf" || rc=1
  check_conf baseline "$T/base.conf" || rc=1
  # learner edit 1: only delete the loopback line
  grep -v '^listen-address=' "$T/armed.conf" > "$T/e1.conf"; check_conf learner-delete-listen "$T/e1.conf" || rc=1
  # learner edit 2: delete it and uncomment the original scoping line
  sed -e '/^listen-address=/d' -e 's/^#interface=/interface=/' "$T/armed.conf" > "$T/e2.conf"; check_conf learner-restore-interface "$T/e2.conf" || rc=1
  return $rc
}

echo "== real configs =="
run_all "$FAE/lab4-name-resolution/break.sh" "$FAE/lab4-name-resolution/setup.sh"; REAL=$?
echo "== mutant: armed config without its eth0 exclusions (must FAIL) =="
mkdir -p "$T/m"
sed '/^except-interface=\${MGMT_IF}$/d' "$FAE/lab4-name-resolution/break.sh" > "$T/m/break.sh"
if QUIET=1 run_all "$T/m/break.sh" "$FAE/lab4-name-resolution/setup.sh" >/dev/null 2>&1; then echo "   mutant SURVIVED"; MUT=1; else echo "   mutant killed"; MUT=0; fi
[ "$REAL" -eq 0 ] && [ "$MUT" -eq 0 ] && { echo "PASS: lab4 configs never serve on eth0 (static)"; exit 0; }
echo "FAIL"; exit 1
