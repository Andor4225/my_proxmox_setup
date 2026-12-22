# fix-ctf-a report (repo only; nothing touched on pve)
CHANGES (ctf/deploy.sh, ctf-lab.md, ctf/README.md)
- Password constant removed from repo (old line's hash absent from all 3 files). Read from /root/ctf/.root-password (0600, owner = running uid, no symlink, 20+ alnum). Missing -> generated 32 alnum (umask 077, tmp+rename, never echoed) on deploy/reset. Fail closed on bad mode/owner/symlink/empty. CTF_PW_FILE override is for tests only, basename pinned to .root-password.
- pct create has no --password. Password set after start via `pct exec -- chpasswd -e` with ONLY a host-computed SHA-512 hash on stdin (openssl passwd -6 -stdin). Deliberate deviation from the brief: a reviewer showed cleartext into a player-owned CT could be captured by a tampered chpasswd.
- rotate-password: needs an existing valid file (refuses if missing), asserts all CTIDs first, old -> .prev (0600; an older .prev is archived as .prev.<ts>.<pid>), new generated, applied to running whitelisted CTs only, per-CT ok/FAILED/skipped, value never printed, exit non-zero if any failed/skipped/unknown or zero ok. Takes no target.
- /root/setup.sh removed from each CT after setup; pushed 0700. Setup/rm/IP-mismatch failures now return 1 (exit 2).
- 240, 241 added to PROTECTED_IDS (all old kept). Whitelist logic unchanged.
- Extra hardening: refuses xtrace; flock on .root-password.lock for deploy/reset/destroy/rotate (fd not leaked to pct); password file validated before reset destroys anything; pct push/destroy failures checked; declined confirms exit non-zero.
- Docs: 2 lines replaced with "stored root-only in /root/ctf/.root-password on pve". ctfplayer123 (player login, intentional) left alone.

TESTS (scratchpad fixctfA-test.sh, fake pct proven reached): bash -n + shellcheck clean; 42/42 pass: missing->generated 0600 32 alnum; bad mode/symlink/basename refused (no create; reset refuses before destroy); planted fake pw never in argv/output/stdin (only a $6$ hash on stdin); rotate touches only 211/212 though 100/240/241/300 "running"; failure/skip reported + rc; missing file refused; xtrace refused; guard refuses 240/241/100/300/216/empty. Mutants (drop mode check, plaintext chpasswd, no -e) each went red.

REVIEW: R1 agy FAIL (2 HIGH set -e in || contexts, 4 MED) + Code Reviewer (2 HIGH: cleartext to CT, rotate false success; 3 MED): valid ones fixed. R2 agy PASS-WITH-FIXES (1 HIGH: setup failure returned 0, fixed) + Code Reviewer: no CRITICAL/HIGH, 3 MED (all-branch confirm exit 0, lock fd leak, IP check advisory): fixed, tests re-run green. Codex out of quota (Code Reviewer = failover). HIGH left: none. Unfixed LOW: no INT trap for temp files; hostname -I output from player CTs is printed (escape-injection, low); deploy of a single CT with the pw file missing generates a new one (rotate fails closed instead). Last two fixes (R2 MEDs) were verified by tests only, no third review pass.

DEPLOY STEPS (on pve, as root, after Gavin approves)
1. cp /root/ctf/deploy.sh /root/ctf/deploy.sh.bak; copy the new deploy.sh over it; chmod 700.
2. Create the password file without printing: `umask 077; head -c 400 /dev/urandom | LC_ALL=C tr -dc A-Za-z0-9 | head -c 32 > /root/ctf/.root-password` (or skip: first deploy/reset generates it).
3. `bash /root/ctf/deploy.sh rotate-password` (211-215; exit 2 and names any CT not running or failed).
4. Remove leftover answers: `for i in 211 212 213 214 215; do pct exec $i -- rm -f /root/setup.sh; done`
5. Verify by mode/count only: `stat -c '%a %U' /root/ctf/.root-password /root/ctf/.root-password.prev*` (expect 600 root); `for i in 211 212 213 214 215; do pct exec $i -- test ! -e /root/setup.sh && echo gone; done | wc -l` (expect 5). Never cat the file.
6. Treat the OLD password as burned: it sat in the repo, Syncthing copies and earlier transcripts; the rotation replaces it.
ROLLBACK: restore deploy.sh.bak (it still has the old constant, so delete it afterwards or re-edit). Old password for CTs is in .root-password.prev; to revert a CT use pct exec chpasswd manually. Repo: revert the 3 files.
