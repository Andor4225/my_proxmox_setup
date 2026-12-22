#!/bin/bash
# test-lab3-key.sh - the lab3 answer key must be reproducible. Generates the dataset
# with EVERY awk found (mawk, gawk), and checks (1) all awks give identical files,
# (2) the sha256 fingerprints baked into verify.sh still match, (3) the answer key
# printed by lab3-answer-key.py equals tests/lab3-answer-key.expected, which is the
# block embedded in SOLUTIONS.md. Exit 0 = all agree.
#   bash fae/tests/test-lab3-key.sh
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; FAE="$(cd "$HERE/.." && pwd)"
T="$(mktemp -d)" || exit 2; trap 'rm -rf "$T"' EXIT
fail=0; ran=0
want_sys="$(sed -n 's/^L3_SHA_SYSLOG="\(.*\)"/\1/p' "$FAE/verify.sh")"
want_auth="$(sed -n 's/^L3_SHA_AUTH="\(.*\)"/\1/p' "$FAE/verify.sh")"
ref=""
for combo in mawk:C mawk:en_US.UTF-8 gawk:C gawk:en_US.UTF-8; do
  a="${combo%%:*}"; loc="${combo#*:}"; tag="$a-$loc"
  command -v "$a" >/dev/null 2>&1 || continue
  mkdir -p "$T/$tag/bin" "$T/$tag/log"; ln -s "$(command -v "$a")" "$T/$tag/bin/awk"
  if ! LC_ALL="$loc" LOGDIR="$T/$tag/log" PATH="$T/$tag/bin:$PATH" bash "$FAE/lab3-log-playground/gen-syslog.sh" >/dev/null 2>&1; then
    echo "FAIL: generator failed under $tag"; fail=1; continue
  fi
  ran=$((ran + 1))
  s="$(sha256sum "$T/$tag/log/syslog" | awk '{print $1}')"; u="$(sha256sum "$T/$tag/log/auth.log" | awk '{print $1}')"
  z="$(zcat "$T/$tag/log/syslog.1.gz" | sha256sum | awk '{print $1}')"
  [ "$s" = "$want_sys" ]  || { echo "FAIL[$tag]: syslog sha256 differs from verify.sh constant ($s)"; fail=1; }
  [ "$u" = "$want_auth" ] || { echo "FAIL[$tag]: auth.log sha256 differs from verify.sh constant ($u)"; fail=1; }
  [ -z "$ref" ] && ref="$z"; [ "$z" = "$ref" ] || { echo "FAIL[$tag]: rotated content differs between awks"; fail=1; }
  python3 -I "$HERE/lab3-answer-key.py" "$T/$tag/log" > "$T/$tag/key.txt" || { echo "FAIL[$tag]: key tool crashed"; fail=1; continue; }
  diff -u "$HERE/lab3-answer-key.expected" "$T/$tag/key.txt" >/dev/null || { echo "FAIL[$tag]: answer key differs from lab3-answer-key.expected"; diff -u "$HERE/lab3-answer-key.expected" "$T/$tag/key.txt" | head -20; fail=1; }
done
[ "$ran" -ge 1 ] || { echo "FAIL: no awk implementation found"; exit 1; }
[ "$fail" -eq 0 ] && echo "PASS: lab3 dataset + answer key reproducible ($ran awk implementation(s))"
exit "$fail"
