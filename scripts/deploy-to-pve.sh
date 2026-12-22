#!/bin/bash
# deploy-to-pve.sh - stage, verify and install repo scripts/units on the pve host.
#
# Runs on the dev machine (NPB7/Windows Git Bash). Remote work goes over ssh.
# Used by the pve-deploy skill (.claude/skills/pve-deploy/SKILL.md); read that
# first: this helper does NOT replace its gates (dual review, Gavin's approval).
#
# usage: deploy-to-pve.sh [options] FILE...
#   FILE is scripts/<name>.sh   -> /usr/local/sbin/<name>.sh      mode 0755
#        systemd/<name>.{service,timer} -> /etc/systemd/system/   mode 0644
#        scripts/tests/<name>.sh -> staged only (stage/tests/), never installed
#   --dry-run          local checks + read-only host gate; writes nothing on the host
#   --stage-only       stage + sha256-verify, then stop (run host tests against it)
#   --stage-dir DIR    install from an already staged dir (hashes re-verified)
#   --reload           after installing a unit: daemon-reload, then fail if a
#                      catch-up run fired or a timer's next fire is not in the future
#   --target HOST      ssh target (default proxmox-pve)
# env overrides (tests only; must be absolute paths): PVE_STAGE_ROOT,
#   PVE_BACKUP_ROOT, PVE_DEST_SBIN, PVE_DEST_UNIT
# exit: 0 ok, 2 usage/local check failed, 3 host gate refused, 4 verify failed,
#       5 catch-up fired or timer not in the future
set -uo pipefail
export LC_ALL=C

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
TARGET=proxmox-pve
DRY=0 STAGE_ONLY=0 RELOAD=0 STAGE_DIR_IN=""
STAGE_ROOT=${PVE_STAGE_ROOT:-/root/staging}
BACKUP_ROOT=${PVE_BACKUP_ROOT:-/root/deploy-backups}
DEST_SBIN=${PVE_DEST_SBIN:-/usr/local/sbin}
DEST_UNIT=${PVE_DEST_UNIT:-/etc/systemd/system}
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=10)

die() { echo "deploy-to-pve: $1" >&2; exit "${2:-2}"; }
# ssh joins its remote args with spaces and the remote login shell re-parses them
rsh() { ssh "${SSH_OPTS[@]}" -- "$TARGET" "$@"; }
# run a script (stdin) on the host as: bash -s -- <args>, every arg shell-quoted
rbash() { local a="" x; for x in "$@"; do a+=" $(printf '%q' "$x")"; done; rsh "bash -s --$a"; }

safe_abs() { [[ "$1" =~ ^/[A-Za-z0-9._/-]+$ && "$1" != *..* ]] || die "unsafe path '$1'"; }
for p in "$STAGE_ROOT" "$BACKUP_ROOT" "$DEST_SBIN" "$DEST_UNIT"; do safe_abs "$p"; done

FILES=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --stage-only) STAGE_ONLY=1 ;;
    --reload) RELOAD=1 ;;
    --stage-dir) [ $# -ge 2 ] || die "--stage-dir needs a value"; STAGE_DIR_IN=$2; shift ;;
    --target) [ $# -ge 2 ] || die "--target needs a value"; TARGET=$2; shift ;;
    -h|--help) sed -n 2,23p "$0"; exit 0 ;;
    -*) die "unknown option $1" ;;
    *) FILES+=("$1") ;;
  esac
  shift
done
[[ "$TARGET" =~ ^[A-Za-z0-9][A-Za-z0-9._@-]*$ ]] || die "unsafe target '$TARGET'"
[ "${#FILES[@]}" -gt 0 ] || die "no files given"
[ -z "$STAGE_DIR_IN" ] || safe_abs "$STAGE_DIR_IN"

# --- 1. local checks: classify, syntax, hash --------------------------------
NAMES=() KINDS=() HASHES=() SRCS=()
for f in "${FILES[@]}"; do
  [ -f "$f" ] && [ ! -L "$f" ] || die "not a regular file: $f"
  src=$(realpath -- "$f")
  rel=${src#"$REPO"/}
  [ "$rel" != "$src" ] || die "outside the repo: $f"
  name=$(basename -- "$src")
  [[ "$name" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "unsafe file name: $name"
  dir=$(dirname -- "$rel")
  case "$dir:$name" in
    scripts/tests:*.sh) kind="test" ;;
    scripts:*.sh)       kind=script ;;
    systemd:*.service|systemd:*.timer) kind=unit ;;
    *) die "not deployable (only scripts/*.sh, systemd/*.service|timer, scripts/tests/*.sh): $rel" ;;
  esac
  case "$kind" in
    script|test)
      bash -n "$src" || die "bash -n failed: $rel"
      if command -v shellcheck >/dev/null; then
        shellcheck -S error "$src" >/dev/null || die "shellcheck error-level finding: $rel"
      fi
      head -c 2 "$src" | grep -q '^#!' || die "no shebang: $rel" ;;
    unit) grep -q '^\[Unit\]' "$src" || die "not a unit file: $rel" ;;
  esac
  for n in "${NAMES[@]+"${NAMES[@]}"}"; do [ "$n" != "$name" ] || die "duplicate name $name"; done
  NAMES+=("$name"); KINDS+=("$kind"); SRCS+=("$src")
  h=$(sha256sum -- "$src" | cut -d' ' -f1)
  [[ "$h" =~ ^[0-9a-f]{64}$ ]] || die "cannot hash $rel"
  HASHES+=("$h")
done

mode_of() { [ "$1" = unit ] && echo 644 || echo 755; }
dest_of() { case "$1" in script) echo "$DEST_SBIN/$2" ;; unit) echo "$DEST_UNIT/$2" ;; *) echo "" ;; esac; }

echo "== plan (target $TARGET) =="
for i in "${!NAMES[@]}"; do
  if [ "${KINDS[$i]}" = test ]; then
    echo "  ${NAMES[$i]}  stage only (tests/)"
  else
    echo "  ${NAMES[$i]}  -> $(dest_of "${KINDS[$i]}" "${NAMES[$i]}")  mode $(mode_of "${KINDS[$i]}")  sha256 ${HASHES[$i]:0:12}"
  fi
done

# --- 2. host gate (read-only): updater idle and outside the update window ----
GATE_SCRIPT='
for u in proxmox-monthly-update.service proxmox-guest-restore.service; do
  s=$(systemctl is-active "$u" 2>/dev/null)
  case "$s" in inactive|failed) ;; *) echo "GATE: $u is state=[$s]"; exit 3 ;; esac
done
now=$(TZ=America/Chicago date +%d:%H%M:%Z) || { echo "GATE: no clock"; exit 3; }
[[ "$now" =~ ^[0-9]{2}:[0-9]{4}:(CST|CDT)$ ]] || { echo "GATE: bad clock [$now]"; exit 3; }
d=${now%%:*}; t=${now#*:}; t=${t%%:*}
if { [ "$d" = 06 ] || [ "$d" = 20 ]; } && [ "$t" -ge 0230 ] && [ "$t" -lt 0400 ]; then
  echo "GATE: inside the update window (day $d $t CT)"; exit 3
fi
echo "gate ok (updater idle, day $d $t CT)"
'
gate_out=$(rbash <<<"$GATE_SCRIPT") ; gate_rc=$?
echo "$gate_out"
[ "$gate_rc" -eq 0 ] || die "host gate refused or unreachable (rc=$gate_rc); nothing was written" 3

if [ "$DRY" -eq 1 ]; then echo "dry-run: stopping before any host write"; exit 0; fi

# --- 3. stage + verify -------------------------------------------------------
TS=$(date +%Y%m%d-%H%M%S)-$$
if [ -n "$STAGE_DIR_IN" ]; then
  STAGE=$STAGE_DIR_IN
else
  STAGE=$STAGE_ROOT/$TS
  rsh "mkdir -p '$STAGE_ROOT' && mkdir -m 700 '$STAGE' && mkdir -m 700 '$STAGE/tests'" \
    || die "cannot create stage dir $STAGE" 4
  for i in "${!NAMES[@]}"; do
    rp=$STAGE/${NAMES[$i]}; [ "${KINDS[$i]}" = test ] && rp=$STAGE/tests/${NAMES[$i]}
    rsh "cat > '$rp'" < "${SRCS[$i]}" || die "upload failed: ${NAMES[$i]}" 4
  done
fi
for i in "${!NAMES[@]}"; do
  rp=$STAGE/${NAMES[$i]}; [ "${KINDS[$i]}" = test ] && rp=$STAGE/tests/${NAMES[$i]}
  got=$(rsh "sha256sum '$rp'" | cut -d' ' -f1)
  [[ "$got" =~ ^[0-9a-f]{64}$ ]] || die "cannot hash staged ${NAMES[$i]} on the host" 4
  [ "$got" = "${HASHES[$i]}" ] || die "staged hash mismatch for ${NAMES[$i]} (local ${HASHES[$i]:0:12}, host ${got:0:12})" 4
done
echo "staged and sha256-verified: $STAGE"
if [ "$STAGE_ONLY" -eq 1 ]; then
  echo "STAGE_DIR=$STAGE"
  echo "next: run the host tests against $STAGE, then re-run with --stage-dir $STAGE to install"
  exit 0
fi

# --- 4. back up previous host files, install atomically ----------------------
BK=$BACKUP_ROOT/$TS
INSTALL_SCRIPT='
stage=$1; bk=$2; shift 2
mkdir -p -m 700 "$bk" || exit 1
for spec in "$@"; do
  name=${spec%%:*}; rest=${spec#*:}; mode=${rest%%:*}; dest=${rest#*:}
  if [ -e "$dest" ]; then cp -p -- "$dest" "$bk/$name" || { echo "backup failed: $dest"; exit 1; }; fi
  tmp="$dest.new.$$"
  install -m "$mode" -- "$stage/$name" "$tmp" && mv -f -- "$tmp" "$dest" || { rm -f -- "$tmp"; echo "install failed: $dest"; exit 1; }
  echo "installed $dest (mode $mode)"
done
'
SPECS=()
for i in "${!NAMES[@]}"; do
  [ "${KINDS[$i]}" = test ] && continue
  SPECS+=("${NAMES[$i]}:$(mode_of "${KINDS[$i]}"):$(dest_of "${KINDS[$i]}" "${NAMES[$i]}")")
done
if [ "${#SPECS[@]}" -eq 0 ]; then echo "only test files given: nothing to install"; exit 0; fi
rbash "$STAGE" "$BK" "${SPECS[@]}" <<<"$INSTALL_SCRIPT" || die "install step failed (check $BK on the host)" 4

# --- 5. verify sha256 + mode + exec bit --------------------------------------
bad=0
for i in "${!NAMES[@]}"; do
  [ "${KINDS[$i]}" = test ] && continue
  d=$(dest_of "${KINDS[$i]}" "${NAMES[$i]}"); want=$(mode_of "${KINDS[$i]}")
  out=$(rsh "sha256sum '$d'; stat -c %a '$d'; if [ -x '$d' ]; then echo X; else echo N; fi")
  h=$(sed -n 1p <<<"$out" | cut -d' ' -f1); m=$(sed -n 2p <<<"$out"); x=$(sed -n 3p <<<"$out")
  ok=1
  [[ "$h" =~ ^[0-9a-f]{64}$ ]] || ok=0
  [ "$h" = "${HASHES[$i]}" ] || ok=0
  [ "$m" = "$want" ] || ok=0
  if [ "${KINDS[$i]}" = script ] && [ "$x" != X ]; then ok=0; fi
  if [ "$ok" -eq 1 ]; then echo "VERIFIED $d sha256 ok mode $m"; else echo "VERIFY FAILED $d (sha ${h:0:12} mode $m exec $x)"; bad=1; fi
done
[ "$bad" -eq 0 ] || { echo "rollback: copy the files in $BK on the host back to their paths (cp -p), then re-verify"; die "post-install verification failed" 4; }

# --- 6. unit reload + catch-up check -----------------------------------------
if [ "$RELOAD" -eq 1 ]; then
  RELOAD_SCRIPT='
svcs="proxmox-monthly-update.service proxmox-guest-restore.service"
declare -A before
for u in $svcs; do
  v=$(systemctl show "$u" -p InactiveExitTimestampMonotonic --value) && [ -n "$v" ] || { echo "cannot read $u"; exit 5; }
  before[$u]=$v
done
systemctl daemon-reload || { echo "daemon-reload failed"; exit 1; }
sleep 3
for u in $svcs; do
  v=$(systemctl show "$u" -p InactiveExitTimestampMonotonic --value) && [ -n "$v" ] || { echo "cannot read $u"; exit 5; }
  state=$(systemctl is-active "$u")
  echo "$u state=$state exit-stamp before=${before[$u]} after=$v"
  case "$state" in inactive|failed) ;; *) echo "CATCHUP: $u state=[$state]"; exit 5 ;; esac
  [ "${before[$u]}" = "$v" ] || { echo "CATCHUP: $u ran during reload"; exit 5; }
done
now=$(date +%s)
for t in "$@"; do
  nx=$(systemctl show "$t" -p NextElapseUSecRealtime --value)
  ns=$(date -d "$nx" +%s 2>/dev/null) || ns=0
  echo "$t next=$nx"
  [ "$ns" -gt "$now" ] || { echo "TIMER: $t next fire is not in the future"; exit 5; }
done
systemctl list-timers --all --no-pager
'
  TIMERS=()
  for i in "${!NAMES[@]}"; do case "${NAMES[$i]}" in *.timer) TIMERS+=("${NAMES[$i]}") ;; esac; done
  rbash "${TIMERS[@]+"${TIMERS[@]}"}" <<<"$RELOAD_SCRIPT" || die "reload check failed: a catch-up run may have fired; check journalctl and reset-failed" 5
fi

echo "done. backups of replaced files: $BK (host). rollback: cp -p $BK/<name> <dest>, then re-verify."
