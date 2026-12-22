# Changelog

Dated events and architectural changes for the Proxmox lab. Newest first. For current state, see [CLAUDE.md](CLAUDE.md).

---

## 2026-12-22 (systems check: all green, two gaps left as is)

- **Read-only check from Windows** (pve-health skill plus a log pass): 51 OK, 0 WARN/CRIT/UNKNOWN. No change on pve.
- **Updater confirmed:** the 2026-12-06 (74 packages) and 2026-12-20 (50 packages) runs both succeeded, rebooted and restored 16/16 guests. Now PVE 9.3.1, kernel `7.0.14-35-pve`. The log-race fix deployed 12-01 works: both runs wrote their health START block to the updater log.
- **Known gap, not fixed (Gavin's decision):** vzdump result emails are not delivered. Direct SMTP to Gmail on port 25 times out, and the bounce to local root then fails because `/etc/aliases.db` is missing (an error line about every 70 min, first seen 2026-08-19). `backup-health-check.sh` does not check vzdump, so a failed Sunday guest backup raises no alert from either path. The pve-health skill does check it.
- **Known gap, not fixed (Gavin's decision):** CT 240 and CT 241 are not in the weekly vzdump job (100/300/900/901 only). No other full backup of CT 240 was found; its snapshots share its disk.
- **Watch:** snapshot pruning runs only on updater runs that do not reboot, and the last three all rebooted. 68 `auto_update_*` snapshots now, +17 per run.
- Docs: PVE/kernel version in `CLAUDE.md` and `AGENTS.md`; pve-health `baseline.md` refreshed.

## 2026-12-05 (printer subnet-route request declined)

- **No change on pve.** The Pi session asked to advertise `192.168.20.215/32` (HP printer, IoT VLAN) from pve alongside `192.168.10.0/24`. Read-only checks: pve still advertises only the /24, RouteAll false, SNAT on, node `tag:proxmox`. The printer answers on 443/631/9100 from pve, and also from NPB7, an ordinary VLAN 10 host. Declined because the only client is Windows, which has accept-routes off on purpose (2026-11-01), so it would never use the route. The real cause, found by the Pi session on Windows: ProtonVPN sent the printer's subnet into the tunnel, and the printer sat on a WSD (discovery) port. The fix was a ProtonVPN split-tunnel exclusion plus adding the printer by IP on Windows.
- `CLAUDE.md`: Tailscale on pve is v1.104.7 (was listed as 1.96.4).

## 2026-12-01 (lab cleanup, web-flag rotation, flag-13 hint, skill fixes)

- **Rollback copies deleted** (Gavin, after FAE verify armed + CTF status were green): snapshots `lab_armed_pre1128` (201-207), `pre_ctf_fix_20261128_121559` (211-215), `pre_flag_rotate_20261127_164719` (211/215) and `/root/fae.bak-20261128`, `/root/ctf.bak-20261128_121559`, `/root/ctf.bak-20261127_164719`.
- **CT 241 port 11434 restriction verified:** ufw is active with default INPUT DROP and one rule, 11434/tcp ALLOW IN from 192.168.10.240. Functional check: CT 240 gets HTTP 200 from `/api/version`; the pve host times out and CT 211 is refused.
- **CT 211 web flags rotated again** (SQLi, Stored XSS, SSRF). A structure grep on `ctf/SOLUTIONS.md` printed them into a session transcript (headings carry the flag). Done in place by a one-off staged tool (3 Codex review rounds): preflight hash check of the host copies, remap dry run on a DB copy, snapshots `pre_flag_rotate_20261201_123116` on 211/215, host copies swapped atomically (old ones in `/root/ctf.bak-20261201_123116`), scoreboard stopped + DB backed up (`/root/ctf.db.bak-20261201_123116` in CT 215) + 3 captures remapped by label (3 rows / 600 pts before and after), setup.sh re-run in 215 and 211. Verify (values never printed): new values only where expected, no old value anywhere on either CT, 0 stale capture rows, HTTP 200 on both, all services active. Repo `setup.sh` x2 and `SOLUTIONS.md` updated to match; the mapping was deleted.
- **Flag 13 evidence gap fixed** (Gavin's decision): CT 214 `notes.txt` now names the `backdoor` login and gives a riddle for its password. Pushed in place (only `notes.txt`, mode 755 kept; a full setup.sh re-run would duplicate the iptables DROP rule), snapshot `pre_notes_20261201_194628` on 214.
- **SOLUTIONS.md desk review:** 13 flags checked against the current setup scripts. Fixed: the Flag 1 UNION payload (the old one never showed the password), Flag 3 (`[::1]` does not work, the internal service is IPv4-only), Flag 11/13 wording, the Flag 12 evidence quote, the Flag 13 window note. `openssl` confirmed present on CT 212 (Flag 7). Still open for the playtest: tiers of Flags 7 and 9.
- **ctf-lab-coach release gate changed** (Gavin's decision): solve scripts are no longer a gate (model safeguards block writing them). The gate is now read-only `pct exec` state checks (flag owner/mode and readers, hashes not values) plus a human playtest, `ctf/PLAYTEST.md` (new, spoiler-free). `templates/solve-check.sh` retired. README CT 212 paragraph, `ctf-lab.md` (flag isolation) and the gap analysis brought up to date; the README's CT 214 row is corrected to 600 points.
- **Skill helper fixes (Codex review owed since 11-27):** `pve-health.sh` now exits 0 (all OK), 1 (WARN/UNKNOWN) or 2 (CRIT), and used to always exit 0. `ctid-preflight.sh` prints no availability PASS when the guest inventory is incomplete (it now also requires the qemu-server dirs) and bounds `-m`/`-d`. New stub tests: 6 + 10 pass. Codex round 2 found 0; the agy leg was guard-blocked (`pve-ssl.pem` string), so a Claude failover pass was done.

## 2026-12-01 (updater log race + fail-closed health gate, DEPLOYED 13:56 CST)

- **Deployed** through the pve-deploy skill after Gavin's Approve: `/usr/local/sbin/proxmox-monthly-update.sh` sha256 `839c8623c7ce…`, mode 0755. Review on the exact bytes: Codex PASS (0 findings), agy PASS-WITH-FIXES (nothing in the changed lines). 81/81 tests locally and on the staged copy on pve. Smoke: `--dry-run` exit 0; its health-check START block landed in `/var/log/proxmox-monthly-update.log` (13:56:10) and NOT in the Pi-polled log, whose last START was the Pi's 13:30 poll. Rollback: previous file in `/root/deploy-backups/20261201-195601-1205055/`. First real run: 2026-12-06 (pve-manager 9.2.32 -> 9.3.1 is pending).
- **Open (agy HIGH, pre-existing, not changed):** the pre-flight running-task check greps `"status":"running"` in `/cluster/tasks`, which PVE may never emit for active tasks (the vzdump lock and backup-activity gates cover the common cases). This needs a live active-task sample before any fix.

- **Race:** the updater's pre-flight ran `backup-health-check.sh` with its default log, so on update days (02:30 + up to 10 min jitter) its START block could land in `/var/log/backup-health-check.log` at the same moment as the Pi monitor's 30-min poll; the Pi reads the LATEST START block and could alert on the updater's block (noisy, not silent). The updater runs the health check exactly once (one call site).
- **Fix:** `proxmox-monthly-update.sh` now sets `BHC_LOG="$LOG"` for that run, so the health output goes to `/var/log/proxmox-monthly-update.log` (already written by the updater, so no new file and no logrotate snippet needed; note pve has no logrotate rule for either log today). The fatal message now points at the updater log. Fail-closed is unchanged: a non-zero health exit still aborts before any upgrade; the updater already exits if its own log is unwritable.
- **Tests:** `scripts/tests/test-update-gates.sh` gained 6 gate cases (extracts the real gate block): 4-5 go red on the old code, all green after (71 pass, 0 fail, run locally and from a staged copy on pve). Deploy via the pve-deploy skill (needs Gavin's approval).
- **Health gate now fails closed when it cannot run (Gavin's decision, 2026-12-01):** if `/usr/local/sbin/backup-health-check.sh` is missing, not a regular file or not executable, the updater now stops with a fatal (exit 1, no snapshots, no upgrade). It used to log "skipping backup health gate" as a warning and upgrade anyway. The gate sits before the `--dry-run` exit, so a dry run reports the same fatal and exits 1 without changing anything. Tests: 9 new gate cases (missing, not executable, directory, empty path, healthy control, gate-before-dry-run ordering), 81 pass; with the old warn-and-continue behaviour restored 6 of them go red. Dual review of the whole updater script: see the report in the session scratchpad; not yet deployed.

## 2026-11-28 (CTF lab fixes deployed)

- **Deployed in place to CT 211-215** (no destroy). Backup `/root/ctf.bak-20261128_121559`, snapshots `pre_ctf_fix_20261128_121559` on 211-215. Full output in `/root/ctf-deploy-20261128_121559.log` (root-only).
  - **deploy.sh:** the root password moved out of the repo into `/root/ctf/.root-password` (0600). It is set via chpasswd with a hash on stdin and never appears in argv. New `rotate-password` subcommand. `/root/setup.sh` is removed from every CT after setup. 240/241 are added to PROTECTED_IDS. **The password was rotated on 211-215** (all ok); the old one had leaked into a subagent transcript and sits in the committed deploy.sh.
  - **Scoreboard (215):** `/reset` needs localhost AND the admin token. `/submit` is rate-limited to 10/min/IP. All 13 flags are gone from the page HTML (opaque ids now), and `/status` no longer returns flag text. Captures kept at 3 rows / 600 pts.
  - **Web (211):** the fetcher accepts only http/https, and redirects are re-validated. The internal service runs as `ctfinternal`, and the web user cannot read its flag. nginx denies source and backup extensions. Debug is off, and setup self-checks.
  - **Privesc (212):** flags 1-3 are each owned by their own service account, which is reached only by that exercise; only the Hard flag is root. The answer file is removed. The setup self-check passed, and a host-side isolation check reads PASS.
- **Checks:** every check PASSED except "password file is 32+ alnum", which was a false FAIL in my check because the file has a trailing newline (32 alnum + LF). Reviewed per fix: A, B and C needed 2-3 rounds, D one; the deploy runner took 3 agy rounds to PASS. Codex was out of quota, so a Claude reviewer stood in.
- **Not done (blocked by model safeguards, `[cyber]`):** per-flag solve scripts were stopped on Sonnet 5.5 and Opus 5.5. The SOLUTIONS.md hint ladders and technique ids were mostly written before the docs agent was also stopped; they are unreviewed against the new designs. Solvability needs a playtest.

## 2026-11-28 (FAE lab fixes deployed)

- **All 10 FAE review fixes** implemented and deployed to CT 201-207 (spoiler-free detail: `fae/reviews/2026-11-27-design-review.md`). README now carries no hints (4-rung ladders per fault in SOLUTIONS.md); new `fae/verify.sh <lab|all> --expect armed|fixed` checks every fault live + boot path + ticket symptom + mgmt, read-only and fail-closed; `deploy.sh status` is per fault; `reset`/`deploy` refuse to pass or snapshot an un-armed lab; tickets carry objective/difficulty/time-box and lost their layer clues; in-guest break/setup scripts removed after arming; lab2 mgmt guard = exactly one default via eth0; lab3 generator deterministic (LC_ALL=C, portable PRNG) with an answer key (**dataset changed**); lab4 dnsmasq explicitly excluded from eth0. Fix 7 (injector persistence) kept and documented as intended (PVE rewrites network/hosts at every start).
- Tests (repo only, `fae/tests/`): test-verify.sh with a fake pct + mutants, lab3 answer-key test. Review: 3 rounds (agy + Claude failover; Codex out of quota; deploy.sh reviewed by Claude only because its OpenVPN key path trips agy's guard). No HIGH left; last small edit set re-tested, not re-reviewed.
- Deploy: `/root/fae.bak-20261128`, snapshots `lab_armed_pre1128` on 201-207, sha256-checked push, `deploy lab4|lab3|lab1|lab2`, `verify all --expect armed` exit 0, one default route via eth0 on all 7, `reset all` + verify exit 0, `--expect fixed` correctly fails on armed labs 1/2/4. DHCP probe on vmbr0: only the router answers. Full output in `/root/fae-deploy-20261127_200641.log` (root-only; spoilers). Delete the `lab_armed_pre1128` snapshots and the backup once satisfied.

## 2026-11-27 (lab reviews + CTF web-flag rotation)

- **Lab design reviews** with the new coach skills (blind subagents, read-only on pve). Reports: `fae/reviews/2026-11-27-design-review.md` and `ctf/reviews/2026-11-27-design-review.md` (flag values masked as FLAGX); each has a `-SPOILERS.md` sibling. FAE: README spoils the labs, `deploy.sh status` is per-box not per-fault, `reset` does not confirm re-arm, no verify scripts / difficulty / time-box / SOLUTIONS hint ladders; deployed README/SOLUTIONS are older than the repo. CTF: CT 212 one root escalation reads all four privesc flags; SSRF accepts file:// (bypasses SQLi/XSS); scoreboard `/reset` is unauthenticated; no solve scripts, playtests or hint costs. Fixes await Gavin's design decisions.
- **Points total corrected to 2600** (4x100 + 5x200 + 4x300, from `FLAG_LOOKUP`) in ctf-lab.md, ctf/README.md, ctf/SOLUTIONS.md, ctf-lab-post-brief.md, the scoreboard banner/comment/install summary, CLAUDE.md, AGENTS.md and the ctf-lab-coach skill. Live scoreboard now shows 2600.
- **Rotated the 3 CT 211 web flags** (SQLi, Stored XSS, SSRF): a test subagent had printed them into a session transcript. New random values, same shape. In place, no `deploy.sh reset`: snapshots `pre_flag_rotate_20261127_164719` on CT 211 + 215, host backup `/root/ctf.bak-20261127_164719`, ctf.db `.backup` inside CT 215; scoreboard stopped, 3 existing captures remapped to the new values by label (dry run then commit, 0 stale rows), setup re-run in CT 211 and 215, services restarted. Verify: 13/13 checks PASS (hash-only), captures 3 rows / 600 pts before and after, HTTP 200 on both. One-off helpers (remap/verify/apply) took 3 review rounds (agy x3 + Claude failover for Codex, which was out of quota): fixed stdin-swallow under `ssh bash -s`, false-PASS paths, positional mapping, typo-commits. Delete the snapshots and backup once satisfied.

## 2026-11-27 (skills)

**Five project skills added under `.claude/skills/` (not in git), plus `scripts/deploy-to-pve.sh`.**

- **`pve-health`**: read-only host check, ~52 checks, compared against a baseline. Live result: `52 OK, 0 WARN, 0 CRIT, 0 UNKNOWN`.
- **`pve-deploy`**: gated deploy flow plus the `scripts/deploy-to-pve.sh` helper. 36 tests ran with stubbed ssh/systemctl; no real-host call reached pve.
- **`pve-guest-builder`**: new-guest rules plus the read-only `ctid-preflight.sh` (live check: CT 216 / .216 free).
- **`fae-lab-coach`**: coach and design modes, with a blind-design option. Without the skill, a test coach gave away the fault within 2-3 turns; with it, the coach held.
- **`ctf-lab-coach`**: design and coach modes, plus `templates/solve-check.sh`.
- Each skill went through a baseline test (without the skill) and a re-test with it. Every script got syntax, shellcheck and second-model review. **Codex was out of quota for every round**, so the reviews were agy (guest-builder, deploy, ctf) or the Claude reviewer failover (pve-health; agy's secret guard tripped on the public cert path). Re-run Codex on all four scripts when the quota is back. The CTF coaching mode has no test evidence: the API safeguards stopped the baseline runs.
- **Found along the way:** `backup-health-check.sh` runs every :00/:30, not only from its 09:00 timer. The caller is confirmed: the Pi host crontab `*/30` runs `~/openclaw/scripts/proxmox-backup-health-check.sh`, which `systemctl start`s the service over ssh. CLAUDE.md now documents it. The CTF scoreboard data sums to 2600 points, while the docs say 2500.

## 2026-11-27

**Docs only: stale facts in CLAUDE.md fixed and AGENTS.md rebuilt (edited from NPB7).**

- **UniFi:** the firewall is now zone-based. The legacy `LAN_IN` rule numbers (#20016, #20011) are marked historical, and the zone-policy trap is documented: an API-created policy lands after the drop, so it has to be reordered in the UI.
- **Machines:** the travel laptop is now Omarchy (`omarchy` / `100.106.54.39`). The old `ubuntu-g7` / `100.87.250.125` entry was removed, since that IP is not on the tailnet. NPB7 (`npb7-agent` / `100.110.66.81`, a.k.a. Venus) was added to the Tailscale list. The SSH-key list notes that the laptop's old key is unverified. NPB7's key was already authorized on pve, and its Tailscale host key was already pinned. Only the LAN IP was unpinned. With Gavin's approval, it was pinned in NPB7's `known_hosts` after its fingerprint matched pve's own ed25519 key (SHA256:clbwrpva…). SSH from NPB7 now works over both paths.
- **AGENTS.md** had drifted far behind: CTF on 201-205, a self-signed-cert line, a find-and-replace token name `root@pam!Codex-mcp`, and old updater text. It was rebuilt as a straight copy of CLAUDE.md, keeping the AI-Orchestrator block unchanged.

## 2026-11-20

**Updater: snapshot-name collision fixed, upgrade applied (PVE 9.2.32, kernel 7.0.14-30), first real guest restore 16/16. Pi monitor alert noise fixed.**

- **What failed.** The 02:38 timer run, the first unattended run since the 11-10 gate fix, passed every pre-flight check. All 17 snapshots then failed with `snapshot name 'auto_update_2026_11' already used`, and the script refused to upgrade, which is correct fail-safe behaviour. Root cause: snapshot names went down only to the month, `date +%Y_%m`, and the 11-10 manual run had already taken `auto_update_2026_11`. The bug had been there since the 07-04 move to the 6th + 20th. It stayed hidden because the SMB gate aborted every run before the snapshot step from 09-06 to 11-06. Check 6 of the health check caught the failure and alerted at 03:00, as designed.
- **Fix** (`scripts/proxmox-monthly-update.sh`):
  - `snapshot_tag()` now produces `YYYY_MM_DD_HHMMSS`, 30 characters (the limit is 40). Seconds also stop a quick same-day rerun from colliding.
  - The 60-day prune now goes through `snap_expired()`, which: never prunes a name it did not create; keeps legacy `auto_update_YYYY_MM` names on their old month-granular rule; prunes nothing on an empty, malformed or non-calendar cutoff (a `date -d` round-trip).
  - A top-level guard refuses to run if the tag is malformed (`date` failed).
- **Review**:
  - Engineering reviewer: its MEDIUM (an anchor-removal mutant survived) and its tag-guard LOW were both applied.
  - Codex (`20261120-085528-212-14144`) VALID, FAIL C1/H1:
    - C1 (a calendar-invalid cutoff such as `2099_00_00`) can't be reached from `date`, but the round-trip check was cheap, so it was applied.
    - H1 (two runs in the same minute collide) was applied as seconds in the tag.
  - agy: PASS.
- **Tests**: `scripts/tests/test-update-gates.sh` now has 64 cases, all passing on the host. 10 of 11 mutants are killed. The survivor removes the cutoff regex, which is now redundant with the round-trip, so the mutant is equivalent. The top-level tag guard was checked live (a bogus tag gives `[FAIL] bad snapshot tag` and rc 1).
- **Deploy + run.** Deployed to `/usr/local/sbin/` (sha256 matches, mode 755), with a backup at `/root/proxmox-monthly-update.sh.bak-20261120`.
  - A dry run at 09:03 deferred correctly, because restic's 09:03 run had 6 files open.
  - The unit was started at 09:23:57 once the backups were quiet. All 17 snapshots were created (`auto_update_2026_11_20_092357`) and 34 packages upgraded, including kernel 7.0.14-30.
  - It recorded 16 running guests, stamped the success marker, and rebooted at 09:26.
  - **`proxmox-guest-restore.service` ran for real for the first time:** 16/16 running (13 started, 3 already up), and the list was archived to `.done`.
  - The health check now shows 0 failures and 0 warnings.
- **Alert noise** (the OpenClaw-side `proxmox-backup-health-check.sh`; see `OpenClawChangelog.md` 2026-11-20):
  - The Discord alerts replayed WARNs from September, because the Pi grepped the whole append-only log.
  - The 06:30 duplicate post came from the Pi rebooting at 06:00, which wiped its `/tmp` dedup state.
  - Fixed: alerts are limited to the latest run, the state is persistent, dedup now fingerprints the issue lines, and a stale-run guard was added. Deployed to the Pi.
- **Lesson**: AI_Brain `feedback_run_tag_granularity_vs_cadence.md`.
- **Docs**: CLAUDE.md (version and kernels, snapshot name, last run). AGENTS.md: its version line was months stale (9.2.3, kernel 7.0.6) and is now current; the rest of AGENTS.md still lags CLAUDE.md.

## 2026-11-19

**Open-thread cleanup, and the dual-review `missing codex_final.md` retention change is PARKED.**

- **UniFi rule #20011 is deleted** (Gavin confirmed). Kali stays on isolated Isol-Net, and CLAUDE.md is updated.
- **The Discord webhook rotation is closed.** It was a stale carry-over from the 11-01 agy leak. The set was rotated on 11-01 and restored to every copy on 11-03 (OC-106). What remains is openclaw's own optional item, in `OpenClawToDo.md`: rotating `PI_ALERT_WEBHOOK` and `NIKKI_OPS_DISCORD_WEBHOOK`.
- **Retention for a normally finished codex leg with a missing `codex_final.md` is PARKED** (Gavin's call). The 11-18 note said this case blocks openclaw's retention copy, which was wrong. Openclaw scanned its 62 `summary.json` runs and found 0 with a `missing` assessment, and retention works (2 folders retained). The value is also low: retention copies an allowlist only (REVIEW_TASK.md, FAILOVER_REQUIRED.txt, codex_final.md, agy_out.md, summary.json) and never `*_stdout.txt`/`*_stderr.txt`. A run with a missing `codex_final.md` would therefore keep only its summary, its marker and the other leg's report. **Revisit only if a real run hits this case.** Openclaw's spec for it:
  - Change only the retention-skip predicate. Do not relabel `missing` as `incomplete` in `secretShapedOutputFiles`, because SKILL.md triage rules 0-3 reason about `missing`.
  - Allow retention only if:
    - the sole missing file is `codex_final.md`;
    - the leg's stdout and stderr are present and scanned clean, with no hits and no scanError (a missing stdout or stderr keeps blocking);
    - every existing skip still applies;
    - the leg stays INVALID (exit 3) and stays in FAILOVER_REQUIRED.
  - Tests, each one falsified:
    - missing final, clean logs → retained, with no codex files in the copy and the leg still INVALID;
    - missing final plus missing `codex_stderr.txt` → not retained, with the exact retainNote;
    - missing final, clean logs, out-of-scope read → not retained.
  - E2E tests must set `DUAL_REVIEW_RETAIN_ROOT` and keep the real-root and `C:\Logs` guards.
  - Process: staged copy, dual review with Code Reviewer failover, all 4 suites under 5.1 and pwsh 7 from a non-pwsh parent, and deploy only on Gavin's approval. Openclaw will log the predicate change in its own changelog if it ships.

## 2026-11-18

**Dual-review runner hardening: Omarchy port verified, then back-ported to the Windows runner.** This closes the carried-over open thread to port the runner hardening to the Omarchy copy. The runner lives in the skill dir (`~/.claude/skills/dual-review`), which is not in git, so this log is its record.

### Omarchy (Linux) port
- I handed the work to the Omarchy Claude Code session over herdr `hc`, with a gitleaks-clean, hash-verified snapshot of the Windows runner.
- The Omarchy session did the port and Gavin approved the live swap there. Its report: `~/staging/dual-review-port-20261118/PORT-REPORT.md` on Omarchy.
- **The report is stale:** it says nothing live changed, but the swap happened afterwards (15:50, backup `~/.claude/skill-backups/dual-review.bak.20261118-155015`).
- Verified from Windows: the live runner is byte-identical to the staged port, and the suites pass against live (42/190/447) with the test trap never hit. `~/.codex/AGENTS.md` there gained a marker-gated "dual-review runs come first" section; backup `AGENTS.md.bak.20261118-160222`.
- hc limitation: a remote terminal can `hc send` only to the terminal that started it, so the Omarchy session could not report back. Launch remote agents with `hc run --on` when a reply is needed.

### Windows back-port (Gavin approved the swap)
- **Coordination:** the openclaw session (failover marker + retention, 15:55) and the AI_Brain session agreed to hold off runner edits during the back-port.
- **Base:** live runner `4e3ba120dae7`. I re-checked it immediately before copying.
- **Five items from Omarchy's `BACKPORT-FOR-WINDOWS.md`:**
  - a launched Codex leg with no stderr sets `outOfScopeReadsError` = `MissingStderr`;
  - whole-tree search roots are reported: `~`, `$HOME`, `$env:USERPROFILE/HOMEDRIVE/HOMEPATH/SystemDrive/APPDATA/LOCALAPPDATA/OneDrive/SystemRoot/ProgramData`, `%X%`, `X:\`, `\`, `/`, `..`, wildcards `\*`/`X:*`, msys `/c/`, all case-insensitive, quoted or not, and in the doubled-backslash form Codex logs;
  - quoted root words glued to a path (`"$HOME"\.env`) are read as one path;
  - timed-out legs: output files with zero hits, or a missing final report, are labelled `incomplete` (no rotate line, still retained). Any hit, or a cut-off secret near EOF (`Test-SecretTailCut`), keeps the alarm;
  - the Codex prompt now starts with `DUAL-REVIEW RUN: read-scoped`.
- **Also fixed in review:** a trailing `..` was trimmed, so a read of OutDir's parent counted as in scope. This bug was pre-existing in the live runner. A quadratic lambda guard was also fixed.
- **Work method:** a subagent worked on a scratchpad copy only. Every fix got a red-first test and a mutant that turns it red.
- **Suites:** 36 / 176 / 757 / 89 before, 36 / 301 / 819 / 89 after, green under Windows PowerShell 5.1 and pwsh 7. Run against the staged copy and again against live. Real retention and `C:\Logs\dual-review` were unchanged.
- **Review:**

  | Round | Codex | Claude Code Reviewer |
  |---|---|---|
  | 1 | PASS-WITH-FIXES, 2H | PASS-WITH-FIXES, 2H/4M |
  | 2 | FAIL | FAIL |
  | 3 | PASS-WITH-FIXES | PASS-WITH-FIXES |
  | 4 (delta) | PASS-WITH-FIXES, 2M | — |
  | 5 (delta) | PASS | — |

  - agy was blocked by the secret-store guard on every run (the runner names `webhook-map.json`), so the Claude Code Reviewer stood in for it each round, per Gavin's policy.
  - **Round 2, Codex report kept closed (rule 0):** one flagged path, `\\Windows\\outside.txt`, is UNC-shaped with host `Windows`, so `CheckHostName` returned `Dns` and the path could not be confirmed absent. The Code Reviewer served as that leg's failover.
  - **Round 4, 11-06 absent-path exception applied:** the only flagged path, `C:\fake\out`, does not exist. `outOfScopeReadsError` was false and there were no store refs, so the report was opened. Its probe-like hits were bare `-----BEGIN` headers with no key material.
  - The input-side real-looking hit in rounds 2-4 was AWS's documented example access key (the one ending `EXAMPLE`) in the test fixtures. Nothing to rotate.
- **Deploy:**
  - Runner `90455f1b788e`, SKILL.md `00d9eb5a051a`, test_agy_scope `fb47cd46ec82`, test_shape_files `c6a774f03c79`.
  - Backups: `~/.claude/skills/dual-review/backup-20261118-backport/` (7 files) and `~/.codex/AGENTS.md.bak-20261118`.
  - `~/.codex/AGENTS.md` gained the marker-gated section at the top.
  - Live smoke review: the marker is line 1 of `codex_prompt.txt`, with 0 out-of-scope reads and no vault paths in the exec log.
- **Accepted residuals (the detector is a backstop, not a control):**
  - Over-reports:
    - a quoted path literal in an assignment or `-match` is counted as a read (AI_Brain hit this live: `$a = 'C:\\Users\\Gavin'`);
    - single-letter `x:` outside Python `lambda`/`case`/`def`;
    - `$env:HOMEDRIVE\` reported twice.
  - Under-reports:
    - a bare `/` between two plain words (`ls / foo`);
    - a cut secret whose prefix is more than 120 chars back with no full match;
    - `gci Env:`;
    - splatted paths.
  - Timing tests are ratio-based with a calibrated control, but remain load-sensitive.
  - A `missing` file on a leg that finished normally still blocks retention. Changing that is optional and left for Gavin. _(2026-11-19: parked; see that entry.)_

## 2026-11-10

**A systems check found the host 217 packages behind: `proxmox-monthly-update` had aborted at pre-flight on all 5 runs since the July update, and nothing alerted. The gate was fixed, a staleness alarm was added to the health check, and the update was run by hand (PVE 9.2.26, kernel 7.0.14-28-pve).**

### Diagnosis
- **Runs aborted:** 2026-09-06, 09-20, 10-06, 10-20 and 11-06 all stopped at pre-flight. The last successful update was the July run (last boot 2026-07-06).
- **Cause:** the gate refused to upgrade when ANY SMB session existed (`smbstatus --processes`). The Windows PC keeps both backup shares mapped 24/7, so an idle session always existed.
- **Why nobody knew:** the unit has no `OnFailure`, and the health check did not look at update freshness.

### Fixes
- **`scripts/proxmox-monthly-update.sh`:**
  - New `backup_activity()` defers only on real activity: a file open over SMB (`smbstatus -L --json`, `open_files`; a missing or non-object value fails closed), or any write under `/mnt/backup-files` or `/mnt/backup-images` in the last 15 min.
  - New `check_backup_quiet()` first requires each backup path to be a mounted ext4 disk (a bare unmounted dir used to scan as quiet). It runs twice: in pre-flight and again right before apt, to close the check-to-apt gap.
  - On success it stamps `/var/lib/proxmox-monthly-update/last-success` (epoch, atomic write).
  - It calls the health check with `BHC_SKIP_UPDATER_CHECK=1`, so a failed previous run cannot deadlock the next one.
  - `fatal()` no longer appends the exit code to its message. The header comment is fixed (it said bi-monthly / first Thursday).
- **`scripts/backup-health-check.sh` check 6:** WARNs when the marker is missing, malformed (must be 1 to 12 digits on one line), future-dated, or older than 20 days, and when the updater unit's last Result was a failure unless a later success superseded it. Skipped only when `BHC_SKIP_UPDATER_CHECK=1`. New test seams: `BHC_LOG`, `BHC_UPDATE_MARKER`. The exit code already feeds OpenClaw's Discord alert (`openclaw/pi-mirror/host-scripts/proxmox-backup-health-check.sh` reads `ExecMainStatus` and forwards the `[WARN]`/`[FAIL]` lines); that channel was verified by reading it.
- **API token `root@pam!claude-mcp`** renewed by Gavin; it now expires **2027-12-31** (CLAUDE.md said ~2026-10-16).

### Tests and review
- New `scripts/tests/test-update-gates.sh`: extracts the real functions, runs in a `/tmp` sandbox, and includes an end-to-end health-check run. Run on the host with `bash test-update-gates.sh <scripts-dir>`. 39 pass, 13/13 mutants killed. A live SMB open from Windows was detected by the real gate.
- **Codex + agy via the dual-review runner.** Round 1: Codex FAIL (1 HIGH: unmounted bare dir read as quiet; 2 MEDIUM: marker lines merged by whitespace stripping, and a TOCTOU between check and apt); agy PASS. All three were fixed. Codex round 2: PASS.

### Deploy and update run
- Deployed to `/usr/local/sbin`, hashes verified, exec bits kept. Backups: `*.bak-20261110`.
- Started manually with `systemctl start` at 10:21. The gate passed both checks; 17 guest snapshots `auto_update_2026_11` were taken. 217 packages installed 10:22 to 10:25; new kernel `7.0.14-28-pve`, rebooted 10:26, back at 10:30.
- **Now pve-manager 9.2.26, running kernel 7.0.14-28-pve**, 0 upgradable, no failed units. The samba-lock nftables rules reloaded (loaded by `samba-lock.service`; `nftables.service` is disabled by design). All mounts ext4, Tailscale up.
- The 13 running guests with onboot=0 (VM 110, CT 201-207, CT 211-215) were restarted from a saved pre-update list; all 16 previously-running guests are running. dfwagentops.com returns 200 (CT 300's nginx listens on 127.0.0.1:80 only, tunnel-fronted, and drops unknown Host headers).
- The health check afterwards: 0 failures, 0 warnings, including "last successful auto-update 0d ago".

### Measured facts
- Windows restic ("Restic Backup - User Files") runs **every hour at :03**, not only nightly. Median 1.8 min, p90 6.2 min, max 63.7 min. Every 02:xx run in November ended by 02:09.
- The Windows SMB client holds closed handles about 10 min after restic exits (exit 10:05:40, 261 handles cleared 10:15:29).
- So the 02:30 slot is quiet. A manual run must start 15+ min after the last restic write and before the next :03. Veeam runs nightly at 04:30.

### Leftovers
- Snapshots: the `auto_update_2026_06` and `_07` snapshots on CT 300 and VM 100 were deleted by hand (Gavin approved). They had been kept because prune runs only on no-reboot runs. Both guests keep `auto_update_2026_11` and the 11-08 vzdump.
- Kernels: 6 superseded kernels were purged (6.17.2-1, 6.17.13-11/-13/-14, 7.0.2-6, 7.0.6-2), keeping the three `proxmox-boot-tool` auto-selects: **7.0.14-28** (running), **7.0.14-3** (previous), **6.17.13-21** (older-series fallback). The GRUB menu lists exactly those three, the default is 7.0.14-28, and `/boot` has 71 GB free. Log: `/root/kernel-purge-20261110.log`.
- **Watch the Veeam disk:** `/mnt/backup-images` is at 67% (35% after the 11-01 reset). The `.vbk` grew 155 to 185 GB, and the 11-10 `.vib` was 66 GB against ~20 GB normal. The health check warns at 85%.

### Post-update guest restore (new)
- **Why:** the lab guests (CT 201-207, 211-215, VM 110) are onboot=0 on purpose. A power cut shouldn't bring the vulnerable CTF lab up, but they stayed down after today's updater reboot; 13 had to be started by hand.
- **Updater:** `record_running_guests`, just before `shutdown -r`, writes `# boot_id <uuid>` plus `CT/VM <id>` lines atomically to `/var/lib/proxmox-monthly-update/restore-guests`. It merges any unresolved earlier list, so a failed restore can't be silently dropped. If recording fails, the updater exits fatally with no reboot, and check 6 alarms.
- **`scripts/proxmox-guest-restore.sh` + `systemd/proxmox-guest-restore.service`:** oneshot, `After=pve-guests pve-cluster pve-ha-* time-sync.target`, ConditionPathExists on the list, `TimeoutStartSec=3600`, enabled. The script:
  - refuses a list with a missing or non-UUID `boot_id`, one written in the current boot, one older than 6 h, or one dated more than 1 h ahead;
  - starts stopped guests (status timeout 30 s, start timeout 120 s);
  - re-checks every guest after a settle period;
  - archives the list to `.done` only if all are running and the file is unchanged (sha256); otherwise it keeps the list and exits 1.
- **`backup-health-check.sh` check 6:** WARNs if the list outlives 60 min, or is future-dated.
- **Tests:** new `scripts/tests/test-guest-restore.sh` (62 pass, stub pct/qm). 22/23 mutants killed; the survivor is equivalent, because the final re-check also fails an unknown guest. The existing suite is still 39/39. Real `pct`/`qm list` output parsed into the same 16 guests as the hand-made list.
- **Review:**
  - Round 1: Codex FAIL (3H/3M), agy PASS-WITH-FIXES (1H/2M/1L). Fixed: list merge, final re-check, status timeouts, `boot_id` instead of clocks, future-date warn, HA ordering. Rejected: the passthrough/HA policy finding, since the host has 0 HA resources and no hostpci/usb passthrough.
  - Round 2: Codex FAIL (2H/1M). Fixed: a failed status call no longer trusted, archive refused if the list changed, strict UUID check.
  - Round 3: Codex PASS.
- **Deploy:** sha256 verified; backups `*.bak-20261110b`. Live test: CT 205 stopped, a list with a foreign `boot_id` written, unit started → CT 205 running, list archived, health check 0 warnings. (`restore-guests.done` holds that test list.)

### Kali firewall (UniFi gateway 192.168.1.1, Network 10.6, legacy firewall)
- **Audit (read-only, local API):** Kali sits on `Isol-Net`, VLAN **77** (the docs said VLAN 70). It could reach **no** lab host. `LAN_IN` #20016 `Isol - Block RFC1918` drops Isol-Net → all private IPs, with no allow rule above it. The `CTF Lab` address group (`.201-.205`) was referenced by no rule, so the whitelist the docs described did not exist. Proxmox's SSH log shows no logins from `192.168.77.x` ever.
- **Change, later abandoned (see Result; Gavin approved; targets and source chosen by Gavin):** the unused `CTF Lab` group was renamed **`Kali Lab Targets`**, with members `.201-.207` (FAE mgmt) and `.211-.215` (CTF).
- **New rule:** `LAN_IN` **#20011** `Kali - Allow lab targets`: accept, source network Isol-Net, all protocols, logging off. It sits above #20016; the readback confirmed the order.
- **Excluded on purpose:** Proxmox `.147` and CT 300 `.220`.
- **How it was done:** fields cloned from rule #20016, so the schema matches. The pre-change rule and group JSON was saved first, for rollback. The API key was read from `credentials/.env` by name and never printed.
- **Result: it did not work.** Gavin confirmed the device `gemini` (192.168.77.108) is the Kali machine. His `ping -c 10 192.168.10.211` lost 100%, and a 5-minute `tcpdump` on `vmbr0` for that host saw **0 packets**. So the gateway drops the traffic leaving Isol-Net, before any lab host. CT 211 itself is fine: gateway `.1`, firewall policy accept, answers the host's ping.
- **Cause (inferred):** Isol-Net's Network Isolation, which the API does not expose and which appears to take precedence over custom `LAN_IN` rules.
- **Decision (Gavin):** keep isolation ON and remove rule #20011 himself. Kali deliberately has no LAN path to the labs.
- **Option offered and declined:** isolation OFF, plus a NEW-connections drop into Isol-Net.

---

## 2026-11-01

**Second Veeam capacity crunch. The Windows "Backup Heartbeat" posted a Veeam Warning every ~6h from 10/31. The cause was Veeam's "Defragment and compact full backup file" step, which cannot fit on the 469 GB target. Fixes: compaction turned off, C: trimmed by 85 GiB, chain reset, and the heartbeat monitor rewritten.**

### Diagnosis
- **The backups themselves were fine.** A restore point landed every night. The Warning came from the post-backup **compact** step (`[FullStorageCompact] Copying 1 Oibs into <new> storage`), which copies the whole full into a new file. It failed with `0x70 ERROR_DISK_FULL` at about 90-100 GB written. Compaction needs roughly the full's size free, about 272 GB; only 70-90 GB was free after each nightly increment.
- **Compaction was found TICKED** in the job's Maintenance tab, despite the 09-02 note "Defragment-and-Compact still OFF". Nothing records when it was re-enabled. Its default schedule (last Saturday of the month) fired on 10/31, and it retried nightly.
- **Why the full grew from ~190 GB to 272.6 GB:** C: grew from ~261 GB used (09-02) to 385 GiB. The biggest single item was **80 GB in `C:\Users\Gavin\Dropbox\.dropbox.cache\old_files`**: leftovers from the Dropbox client, which is no longer installed (Proton Drive migration started 10/16). Veeam's free-space log shows a ~91 GB drop on 10/24, matching new data landing on C:. All 09-02 relocations (Ollama, PlatformIO, Arduino, Steam) still hold.
- The **heartbeat was right** to alert, but its message named the wrong share (`backup-files\veeam`), dropped the cause, never filtered by job, skipped staleness after a Warning, and muted new failing sessions for 6h.

### Fixes
- **Veeam (Gavin, in the Agent UI):** unticked "Defragment and compact full backup file". On this target it can never succeed. Veeam reuses blocks freed by the nightly merges, so the full grows only slowly without it.
- **C: trim (85 GiB, 385 → 300 GiB used):** deleted the Dropbox `old_files` cache (Gavin confirmed the data is in Proton Drive) and a stray 5 GB Claude task-output file in `%TEMP%`.
- **Chain reset (09-02 procedure):** confirmed restic current and no SMB locks, then deleted the 5 chain files in `/mnt/backup-images/Window-Backup_1/` (sdd 82% → 1%). Gavin started Back Up Now at 09:43, and Veeam created a **new folder `Window-Backup_2`**, as it created `_1` on 09-02. **The fresh full finished at 10:35 with Success: 155.2 GB (was 272.6 GB). sdd is at 35% used, 290 GB free**, written at ~3.7 GB/min; PVE CPU peaked around 73 °C. The empty `Window-Backup` and `Window-Backup_1` leftover folders were removed at the end of the session, after a check showed 0 entries and 0 SMB locks; `rmdir` would refuse a non-empty folder. `Window-Backup_2` is now the only folder on sdd. `backup-health-check.sh` scans `/mnt/backup-images` recursively, so folder renames don't affect it.
- **Heartbeat rewrite** (`utilities\restic\backup-heartbeat.ps1`; backup at `.bak-20261101`; new Pester suite `backup-heartbeat.Tests.ps1`, 104 tests, mutation-checked):
  - filters event-190 sessions by job `Window-Backup`;
  - Warning reads as "restore point created but a post-backup step failed: <cause>", Error as "backup FAILED";
  - always reports hours since the newest session and since the last success;
  - rejects future-dated records;
  - per-condition alert signatures: a new failing session alerts immediately, the same one reminds after 24h (Veeam) or 6h (restic, service); recovery keeps the signature (anti-flap);
  - the cause sanitizer is **fail-closed** (any credential/auth keyword withholds the cause), and every exception message is sanitized before Discord or the log;
  - `allowed_mentions` is off;
  - the correct share (`backup-images`) is named.

  Deployed 10:20, and the first run sent one new-format alert. Known limitations: a future-dated record is trusted once the clock reaches it; a state-save failure re-alerts every run; the PS 5.1 `-AsHashtable` issue is pre-existing (the task runs pwsh).
- **Review:** Codex (via the runner) reviewed 3 rounds, and every finding was checked against the code; some were rejected with reasons. **agy was replaced by the Claude Code Reviewer agent** for the heartbeat change because of the incident below.
- **Heartbeat follow-up (11:27): double period fixed.** Veeam's cause text ends in its own `.`, so alerts read `has failed.. Newest session`. The separator before "Newest session" is now a single space when the cause already ends in `. ! ?` (optionally followed by a quote), which also keeps a truncation's `...` intact.
  - 4 new Pester tests (suite 108). The original script fails 3 of them, and an unanchored-regex variant fails 1.
  - Backup at `.bak-20261101b`.
  - **Review substitution:** the Codex leg said PASS but was INVALID (its `Checked:` named no input file), so the Claude Code Reviewer stood in (PASS). Its two LOW findings were applied: a stronger test, and the quote case. The task must keep the launcher's `pwsh` argument (the 5.1 `-AsHashtable` limitation above).

### Security incident: Discord webhooks exposed to agy
During the pre-change review, the agy leg opened `openclaw\discord-bot\webhook-map.json` (line 35 of the heartbeat names it). That sent live Discord webhook URLs to agy's model. Six agy brain transcripts (10/18 to 11/01) held webhook URLs; their `logs` folders were deleted, and a re-scan of `~\.gemini` finds none. **Rotate the webhooks in `webhook-map.json`.** **Dual-review runner hardened and deployed shortly after 11:00 (Gavin approved).** The 11:00 heartbeat run then posted "✅ Veeam backups recovered" for the 10:35 Back Up Now success. Changes to `~\.claude\skills\dual-review\` (backup in `backup-20261101\`):
- both the agy and Codex prompts limit reads to REVIEW_TASK.md and inputs\;
- a pre-launch guard scans inputs, file names, source paths, the Brief and the diff for secret-store references and skips agy when one matches (it fails over to the Claude Code Reviewer). The audited `-AllowAgySecretRefs` override is for Gavin's per-run approval only;
- post-run detectors record possible reads outside the inputs (`outOfScopeReads.{agy,codex}`) and flag secret-shaped strings in reviewer output;
- new `tests\test_agy_scope.ps1` (154 checks, PATH-trapped so tests can never launch real agy).

The guard is documented as a backstop, not a control. It was reviewed over 2 rounds by Codex and the Claude Code Reviewer. The `claude_mods\staging` copy of the runner (the Omarchy port) is separate and still needs this port. Lesson: AI_Brain `feedback_agy_review_reads_secret_files_outside_inputs`.

### Side finding: Tailscale blip took this Windows PC off the LAN
At ~08:57 the Proxmox and Pi Tailscale nodes lost the coordination server for a few minutes. Windows has `RouteAll: true` (accept-routes), so the `192.168.10.0/24` subnet route via `proxmox-pve` overrode the directly connected LAN, and every LAN host (even the `.1` gateway) went unreachable. Workaround: `ssh -b 192.168.10.97 …` forces the Ethernet source. **Fixed at 10:25 with Gavin's approval:** ran `tailscale set --accept-routes=false` on the Windows PC. LAN traffic now goes out `Ethernet 3`. The tailnet SMB path to `100.81.116.89:445` (restic and Veeam) was verified still reachable, and the in-flight Veeam full kept writing.

---

## 2026-09-02

**Veeam target disk (backup-images, sdd) filled to 94%; root-caused as a capacity mismatch, not a fault. Trimmed the Windows C: drive by ~60 GB, reset the Veeam config (3-day retention, volume-level C:-only), and deleted the bloated old chain so a fresh lean full can be taken.**

### The two alerts
- Veeam nightly session finished with a **level-3 Warning** (low target space) at 04:41.
- `backup-health-check` fired `[WARN] /mnt/backup-images is 92→94% full`.
Both were the **same root cause**: the Veeam target was nearly full. Backups themselves were valid and current (latest restore point 2 h old, health check otherwise green).

### Diagnosis
`backup-images` (sdd, 469 GB) held **418 GB**: one 238 GB full (`.vbk`, 08-26) + 10 incrementals, several huge (**89 GB on 09-01**, 22 GB on 09-02, 20-25 GB on others). Windows-side investigation (via the Windows Machine Steward agent) found the driver: **Veeam images the entire 321 GB C: volume**, and C: is mostly reproducible/cloud data churning daily. This is a *structural* mismatch — a 469 GB disk can't hold a forever-forward image of a 321 GB volume with this change rate (the `.vbk` only grows, since forever-forward merges incrementals into it). See AI_Brain `reference_proxmox_backup_layout`.

### C: cleanup (~60 GB reclaimed, 321 → 261 GB used)
The Windows Machine Steward agent verified each move is safe/non-destructive first (D: is a fixed internal Samsung 850 EVO SSD, separate disk from C:; nothing irreplaceable loses coverage since it's cloud/reproducible and restic covers the real data). Executed:
- **Cleared caches** via each tool's own cleaner: `npm cache clean --force`, `pip cache purge`, `uv cache clean` (~10 GB).
- **Moved to D: (env-var relocation, verified):** `.ollama\models` → `D:\ollama\models` (set `OLLAMA_MODELS`; `ollama list` functionally confirmed; keypair left in place); `.platformio` → `D:\platformio` (set `PLATFORMIO_CORE_DIR`; PIO rebuilds its penv on next launch); `AppData\Local\Arduino15` → `D:\Arduino15` (rewrote `data:` + `builtin.libraries:` in `.arduinoIDE\arduino-cli.yaml`, backup kept).
- **User moved via app:** Steam library (15 GB → `D:\SteamLibrary`).
- **Dropbox: deliberately NOT moved** — it shows 80 GB total but only **~10 GB on disk** (the rest are Cloud-Filter online-only placeholders that take ~0 disk and ~0 image space). Not worth moving.

### Veeam reconfig (user, in the Agent UI)
- Retention **7 → 3 days** ("Keep backups for").
- Backup mode **Entire computer → Volume-level, C: only** (D: is now excluded from the image — restic already covers the important D: folders). This is what makes the C:→D: moves actually shrink the image.
- Confirmed: no periodic active fulls; Defragment-and-Compact still OFF (turn ON once there's headroom).

### Old chain deleted (to allow a lean fresh full)
The cleanup shrinks *future* backups, not the existing one — the bloated 418 GB chain still occupied the disk. Veeam Agent (free edition) has no "delete from disk" UI, so with the user's explicit go-ahead and restic verified current as the data safety net, the chain files (`*.vbk *.vib *.vbm` in `/mnt/backup-images/Window-Backup/`) were deleted directly on the host. **sdd 94% → 1% used (445 GB free)**; restic on sdc untouched; folder ownership (`gavin:gavin`) preserved for Veeam. User to run **Back Up Now** → fresh ~190 GB full (from trimmed C:), which now fits with huge headroom. Expect a ~90 °C thermal spike + OpenClaw temp alert during the one-time full (benign; more evidence for raising the OpenClaw threshold 85 → ~93 °C).

---

## 2026-08-22

**Fixed the "backup health CHECK BROKEN" alert (monitor lost its exec bit — backups were fine), and created VM 110 for an Omarchy Linux try-out.**

### backup-health-check.service failing 203/EXEC — monitor broken, backups healthy
OpenClaw reported the health check as broken (`ExecMainStatus=203`). Two things were conflated in the alert:
- **Stale (resolved):** the 2026-08-11 "Veeam migration in progress / no restore points in `/mnt/backup-images`" WARN lines. The migration has since **completed** — `backup-images` (sdd, canonical target) now holds a full `.vbk` (Aug 15) plus daily `.vib` incrementals through today (Aug 22 04:30). Veeam is healthy and current.
- **The real live failure:** `/usr/local/sbin/backup-health-check.sh` was `-rw-r--r--` — **the executable bit was lost when the script was rewritten on Aug 17**, so systemd couldn't exec it (`203/EXEC`, "Permission denied") every 30 min. Fix: `chmod +x`; verified it now runs clean (**exit 0, "0 failures, 0 warnings"** — both mounts OK, restic 0h fresh, Veeam 5h old, no USB errors), then `reset-failed`. Service now `ExecMainStatus=0`, timer enabled (next Sun 09:01). The deployed script's SHA **matches the repo copy** (`scripts/backup-health-check.sh`, which is `+x`), so only the deploy dropped the bit — a redeploy of this file must re-apply `chmod +x` (scp/write default to 644). Textbook [[feedback_backup_monitor_path_drift]]: the monitor's own failure looked like a backup failure.

### VM 110 — omarchy (Arch/Hyprland desktop try-out)
Uploaded `omarchy-4.0.0.iso` (5.84 GB, byte-verified) to `local` ISO storage and created **VM 110** on sata-vmstorage: UEFI/OVMF, q35, `cpu host`, 2c/8 GB/64 GB, virtio-gpu, virtio net. Running and booting the installer (a boot spike briefly hit 94°C, settled to ~47°C idle — under the 100°C crit). Caveat: no GPU passthrough, so Hyprland uses software rendering and may be sluggish. Excluded from the weekly vzdump job (disposable). See CLAUDE.md.

### Docs
Wrote `ctf-lab-post-brief.md` (a LinkedIn-post source brief for the CTF lab, mirroring `linkedin-post-brief.md`); both are gitignored as career/branding docs.

---

## 2026-08-14

**Diagnosed the nightly ~8pm "CPU 88–90°C" OpenClaw alert as the Windows restic backup, and capped its upload rate to flatten the spike. Not a fault — benign transient.**

- **Root cause:** the 8pm alert is OpenClaw's health poll landing during the nightly **Windows restic backup**, which pushes over SMB-over-Tailscale to the OWC enclosure (`/mnt/backup-files/restic`). Confirmed live: restic's own files (`restic/keys|locks|snapshots|index`) were open on the share at 20:03, sourced from the Windows box `100.101.161.87`. On the 2-core i3-1115G4, the upload phase runs Tailscale AES + smbd + USB I/O on both cores → ~88–90°C.
- **Benign:** throttle/crit is 100°C; **zero thermal-throttle events ever logged**; idle the rest of the day at ~44°C; NVMe 39–50°C (crit 79.8°C). The monitor correctly reported a real-but-harmless burst that crosses its 85°C threshold.
- **Fix (option 1 of 2):** capped restic's upload to **20 MiB/s** via a new `[int]$UploadLimitKiBps = 20480` in the Windows `utilities/restic/restic-backup.ps1`, applied to both `backup` and `forget --prune` (prune repacks/uploads too). Slower backups (accepted); incrementals are small so most nights are unaffected. PowerShell-parsed, restic-flag-verified (0.19.1), and reviewed (APPROVE, 0 defects). The alternative (raising the OpenClaw threshold to ~92°C) was **not** done — left as a future option.
- **Storage at diagnosis time:** VM/CT pools nearly empty (`local-lvm` 8%, `sata-vmstorage` <1%, `pve-root` 18%). Only the OWC backup targets carry real usage — **restic `backup-files` 73% (120 GB free)** is the one to watch; Veeam `backup-images` 55% (202 GB free).

### Used the free space to close a real backup gap + widen coverage

Discussion of what to do with the free storage led to two additions (and a deliberate non-change):

- **NEW: weekly Proxmox guest backups (`vzdump`).** The VMs/CTs had **no actual backup** — only same-disk snapshots, which don't survive a disk/pool loss. Created a backup job (id `6253684c…`): guests **100, 300, 900, 901** → `sata-backups`, `mode=snapshot` (no downtime), `compress=zstd`, `schedule=sun 05:30`, `prune-backups=keep-last=4`. Tuned `/etc/vzdump.conf` gentle for the 2-core CPU (`zstd: 1`, `bwlimit: 80000`). First run executed and **verified**: 4/4 archives (ubuntu-target 5.6 G, web-server 251 M, staging-tmpl 1007 M, managed-tmpl 1.1 G ≈ 8 G total), zstd-integrity-checked, PVE lists all four as restorable. The reproducible CTF/FAE labs were **excluded** (they rebuild from the GitHub deploy scripts).
- **NEW: D: drive coverage in restic.** Added six important, non-reproducible D: folders (`AI_Brain_Archive`, `OpenClaw_Backup`, `.claude`, `.gemini`, `Word Documents`, `CurvesOrNot_Project`; ≈ 6 GB) to the Windows `restic-backup.ps1`, via a runtime `Test-Path` filter so a renamed folder logs a WARN instead of failing the whole backup. Bulky/reproducible D: content (34 GB DeAuthorization Logs, iTunes, .exe installers) deliberately left out — flagged to the operator as an add-if-wanted decision. Takes effect on the next nightly restic run.
- **NOT done (deliberate):** did **not** move the restic/Veeam repos onto the internal free space — the OWC enclosure being a *separate device* from both the Windows box and the Proxmox internal disks is what makes those backups sound; keeping them isolated. Remaining free space left as headroom for planned lab VMs.

### Reviews + a caught CRITICAL (restic D: change)

The restic script change was dual-reviewed. Codebase reviewer caught a **CRITICAL**: `Start-Process -ArgumentList` space-joins array elements without quoting, so `D:\Word Documents` (the first space-containing path ever added) would split into two args and fail every run. Fixed by quoting whitespace-containing elements inside `Invoke-Restic` (fixes it for all callers). **Verified with real restic against a throwaway repo:** unquoted → exit 1 "`D:\Word does not exist, skipping`"; quoted → exit 0, path accepted. Also folded in the DEFENSIVE finding: restic **exit 3** (some files unreadable/locked) is now treated as success-with-warning so it doesn't abort and skip `forget/prune`. (Codex still unavailable — Windows sandbox broken — so a reviewer subagent was the second opinion.)

### Thermal note (reinforced)

The first `vzdump` run peaked at **91°C** even with `zstd:1` + bwlimit — confirming the box is fundamentally cooling-limited: *any* sustained backup (restic or vzdump) spikes it to ~90°C, and none throttle. So the weekly Sunday-05:30 vzdump **will** trip the 85°C OpenClaw alert too. Standing recommendation (not yet actioned): **raise the OpenClaw CPU-temp threshold from 85°C to ~93°C** so normal backups stop paging while genuinely dangerous temps still do. (Pi/OpenClaw side.)

---

## 2026-08-13

**Repo put under version control and pushed to a private GitHub backup — `github.com/Andor4225/my_proxmox_setup` — after a two-pass secret/PII audit. First commit `3278756`, 47 files.**

- **Goal:** a cloud-backed source of truth so the lab survives a machine loss, with no secrets or personal info committed even though the repo is private.
- **Excluded (`.gitignore`):** `.env` (the only home of the Proxmox API token + a Cloudflare tunnel token), private-key material, `node_modules/`, `dist/`, local tooling state (`.claude/`, `.omc/`), `ClaudeResumeLast.txt`, `*.bak*`, `id_*.pub`, and the two non-lab business/career docs (`dfwagentops.md`, `linkedin-post-brief.md`). Added `.env.example` (placeholder shape) and a repo-root `README.md`.
- **Sanitized:** the `mistag27@` Tailscale-account handle scrubbed from CLAUDE.md + AGENTS.md; the 6 now-dangling `dfwagentops.md` doc-map/tree references in both files replaced with "kept in local tree, not committed" notes. Infrastructure identifiers (internal 192.168.x IPs, Tailscale CGNAT 100.x, hostnames, SSH **public**-key fingerprints) deliberately **kept** — non-routable and needed to rebuild from the backup.
- **`.gitattributes`** forces LF on all tracked text so the Linux-bound shell scripts don't get CRLF-corrupted when cloned/checked out.
- **Private commit identity:** repo-scoped `user.name/email` set to `Andor4225 <Andor4225@users.noreply.github.com>` (LOCAL config only — the global `Gavin Walsh <mistag27@…>` identity is untouched), so no real email enters commit history.
- **Two independent pre-push audits** (a content pattern-sweep + an independent security-reviewer subagent) both returned CLEAR: no hardcoded token, no private keys, no cloud/Cloudflare secret, no real PII. Only accepted lab content flagged (deliberately-weak `ctf/`+`fae/` challenge creds, `FLAG{}` strings, the public jwt.io demo JWT, fake `security@megacorp.io`). Codex was not used for this pass — its Windows sandbox runner is still broken.
- **Post-push verify:** remote HEAD == local, 47 files, confirmed no excluded/secret path present on the remote.
- **Third scanner + automated gate (gitleaks):** ran `gitleaks git` over the history — the only hits were the intentional lab decoys (`MEGACORP-2024`, the jwt.io demo JWT), now allowlisted by exact regex in a committed `.gitleaks.toml` (extends the default ruleset; real secrets still caught). A working-tree scan flagged only the untracked `.env` (positive control — the real secrets provably live nowhere in git). Added a **tracked pre-commit hook** (`hooks/pre-commit` + `core.hooksPath=hooks`) that runs `gitleaks git --staged --redact` and blocks any commit introducing a secret; fail-open-but-loud if gitleaks is absent, distinguishes a finding (exit 1) from a scanner error. Reviewed (0 critical) and functionally tested both ways (blocks a staged fake AWS key; allows clean commits). Enable per clone: `git config core.hooksPath hooks`.
- **Auth note:** the `gh` CLI login had expired, but `git push` works through Git Credential Manager. Pushes are also gated by the session's auto-mode classifier, so they must be run interactively (`! git push`) or via an added `Bash(git push:*)` permission rule.

---

## 2026-07-28

**CTF lab rebuilt on CTIDs 211–215 (unprivileged, static IPs) alongside the FAE labs. Kali SSH key added to the host. Three flag-breaking bugs found by deploying and testing — all three were documented in `lxc-gotchas.md` and none had ever actually been fixed in the scripts.**

### CTF redeploy — new CTID range
The lab was decommissioned 2026-07-04 when its CTIDs 201–205 went to the FAE labs. Rebuilt on **211–215 / `192.168.10.211-215`** so both labs coexist; the FAE containers were never touched. Addressing changed from **DHCP → static** (`gw=192.168.10.1`): the old script used `ip=dhcp` while `ctf-lab.md` documented static IPs, which also made the Kali firewall whitelist unreliable.
- `.211-.215` confirmed unused (ping + ARP) before deploying.
- ⚠️ **Outstanding user action:** the UniFi VLAN70→VLAN10 whitelist still covers `.201-.205` and must be widened to `.211-.215` for Kali. Tailscale access is unaffected.

### Containers are now unprivileged
Was privileged + `nesting=1`; now `--unprivileged 1` with no features. These containers are deliberately vulnerable *and* Kali-reachable, and solving a privesc challenge is *supposed* to give container root — under a privileged LXC that is effectively PVE host root, on a host also running CT 300 (dfwagentops.com production) and the backup shares. Verified no challenge script uses docker/mount/modprobe, and confirmed empirically that SUID still works unprivileged (no `nosuid` on the rootfs; the binary escalates).

### Three flag-breaking bugs, all pre-existing, all caught only by testing
Each was already written up in `lxc-gotchas.md`; the fix had never been applied to the script it described.
- **knockd dead on every deploy (gotcha #3).** `setup.sh` auto-detected the interface via `ip -o link show`, which returns `eth0@if96` in LXC — knockd passes that to pcap and exits with "No such device exists". The `-z` fallback to `eth0` was dead code because the value is never empty. Port knocking (a network-recon flag) had never worked. Hardcoded `-i eth0`; verified the full sequence 7000→8000→9000 → `OPEN SESAME` → iptables rule → 2222 open.
- **SUID bit never set (gotcha #8).** `linux-privesc/setup.sh` ran `chmod u+s` → `chmod 4755` → **`chown root:root`**, and `chown` clears setuid/setgid per POSIX — even when ownership does not change. The binary shipped `-rwxr-xr-x` and the privesc flag was unobtainable, while the script reported success. Reordered to chown-then-chmod; proven on the host both ways.
- **nginx served the default site (gotcha #1).** The vhost was correct and `sites-enabled/default` *was* removed, but `systemctl enable --now nginx` does not reload an already-running unit and apt starts nginx at install time, so port 80 returned "Welcome to nginx!" while the app sat on :8080. Added an explicit `systemctl restart nginx`.

All three fixes were validated by `deploy.sh reset web|privesc|network` from scratch — not by the manual live patches used to diagnose them.

### CT 212 privesc was shipping only 1 of its 4 flags — three stacked `set -e` bugs
Writing the README/SOLUTIONS surfaced that the batch-tolerant deployer (new this session) was logging `setup.sh in ctf-linux-privesc exited non-zero`. The privesc setup script had been **aborting mid-run on every deploy since long before this session**, silently — the old fail-fast deployer would have killed the whole batch, so this had simply never been visible. Three independent `set -euo pipefail` traps, each hidden behind the one before it:
- **Flag 2 (cron) killed the script.** `(crontab -l 2>/dev/null | grep -v ...; echo "$LINE") | crontab -` — on a fresh container root has no crontab, so `crontab -l` exits 1 and `grep -v` exits 1 on empty input; under `set -e` the **subshell** died before `echo` ran and `pipefail` propagated it out. So flags 2, 3 and 4 (cron, sudo, writable-passwd) plus both decoys were **never configured**. Rebuilt as an explicit temp-file construction with `|| true` guards.
- **The two decoy SUID binaries had the same chown-after-chmod bug** as the real one, so `sysinfo` and `healthcheck` shipped non-SUID — the red herrings silently did not exist. (The real `statuscheck` was already fixed above.)
- **The self-verify block killed the script on its first PASS.** `((PASS++))` returns exit status 1 when `PASS` is 0 (post-increment yields the old value, 0 → arithmetic-false), and under `set -e` that aborted the script on the very first passing check — so even after the earlier fixes it still exited non-zero. Changed to `PASS=$((PASS+1))` / `FAIL=$((FAIL+1))`.
- After all three: the container's own self-check reports **15 passed, 0 failed**, and all four privesc vectors (SUID PATH-hijack, writable cron, sudo/vim, writable /etc/passwd) were confirmed exploitable from the `ctfplayer` account. This is the clearest evidence yet that the batch-tolerance + per-target exit-2 changes to `deploy.sh` earn their keep: they converted a silent 3-flag loss into a visible warning.

### privesc setup.sh review (Code Reviewer) — 2 CRITICAL, applied
After the three fixes, a Code Reviewer pass found the fixes correct but surfaced a deeper issue: **the script always exited 0 regardless of its own verify tally**, so `deploy.sh`'s "setup.sh exited non-zero" guard could never fire on a verification failure — a half-configured challenge would still ship looking successful. Fixed: the verify block's `FAIL` count now drives `exit 1` (C-1), and the bare `crontab "$TMP_CRON"` install is guarded so a failure surfaces as a `[FAIL]` in the tally rather than aborting the whole script (C-2). Also applied the useful DEFENSIVE/COSMETIC findings: swapped the last inverted `chmod 0777; chown` pair on `backup.sh` (uniform chown-first rule so no future edit reintroduces the setuid bug), `groupadd`/`mkdir -p` guards on the standalone-rerun paths, two new verify checks (`vim` present for flag 3, `sshd -t` config valid), and anchored the tally's `grep` matches. Re-deployed from scratch: **17 passed, 0 failed**, all four vectors still exploitable. Codex's parallel pass returned clean findings but again carried the `windows sandbox … runner pipe-in` error mid-trace, so the Code Reviewer was the trusted reviewer.

### Docs
Wrote `ctf/README.md` (spoiler-free: access, per-target briefs, scoring, management) and `ctf/SOLUTIONS.md` (full walkthroughs + all 13 flags, cross-checked byte-for-byte against the scoreboard's flag list). Every flag value, seeded credential, and helper-script signature in the walkthroughs was verified against the live containers. Added `lxc-gotchas.md` #11 (chown clears setuid) and #12 (three `set -e` truncation traps).

### deploy.sh hardening (Code Reviewer + Codex)
Codex returned 1 CRITICAL, Code Reviewer 4 CRITICAL / 9 DEFENSIVE / 4 COSMETIC. Applied:
- **Guard failed open (both reviewers, independently).** `assert_safe_ctid` used `[ "$ctid" -lt 211 ]`; on an empty or non-numeric value `test` returns **2**, and because it sat in an `if` condition it was exempt from `set -e` — so the condition read false and the guard *returned success*. The triggering values are exactly what a field-order mistake in `CONTAINERS` produces (a container name, a script path). Reproduced failing open, replaced with an exact-string whitelist derived from `CONTAINERS` itself so it cannot drift, then re-verified: 9 malformed/protected inputs refused, 5 valid CTIDs allowed.
- `actual_ip=$(pct exec ... | awk ...)` under `pipefail` killed the whole run and made the `-z` branch written to handle it unreachable → `|| true`.
- One failing container aborted the remaining batch → per-target `rc` capture, `failed` counter, exit 2 on partial failure.
- `destroy`/`reset` now **require an explicit target** (no `all` default — a forgotten argument used to mean "destroy everything", which becomes silent under `CTF_ASSUME_YES=1`); single-target destroy/reset now prompt too; `pct destroy` failure no longer swallowed by `|| true`; `err`/`warn` → stderr; `PROTECTED_IDS` → array; printf no longer counts ANSI bytes toward column width.
- **Codex trace note:** both Codex passes contained `windows sandbox: timed out after 15000ms connecting runner pipe-in` (it can review inlined content but its tool-exec is still broken), so per the dual-review rule its passes are not trusted on their own. Its CRITICAL stands only because it was independently reproduced and independently found by the Code Reviewer. agy was unavailable (needs OAuth).

### SSH
Added the Kali VM public key (`kali@kali`, ed25519, `SHA256:gk3pC+wQ/ridjGkZTKgwrs2U/oZieZHdB27SHhhMUis`) to `/root/.ssh/authorized_keys`. That path is a symlink into pmxcfs (`/etc/pve/priv/authorized_keys`), so it was updated read-modify-write rather than appended; prior file backed up first. Host now carries 6 keys.

---

## 2026-07-21

**Lab 1 rebuilt with a new fault set (v2); Lab 4 "Name Resolution Failure" added (CT 206/207, vmbr3). A fault that passed every check shipped inert — caught only by behavioural testing.**

### Lab 1 v2 — new fault set (ticket NSL-49206)
v1 was solved and its solutions read, so the exercise was spent. v2 deliberately bars `ip addr` / `ip route` / `ip neigh` as primary discovery tools — all three v2 faults are invisible to them:
- **Fault 1 (CT 202)** — nftables `inet plant_filter` drops **ICMP echo-request only** on eth1; TCP untouched, so `nc -vz 10.10.10.20 22` succeeds while `ping` fails. Rules 1–2 accept `iifname eth0` / `ip saddr 192.168.10.0/24` *before* the drop, which is what keeps SSH alive. Found with `nft list ruleset`.
- **Fault 2 (CT 202)** — strict `rp_filter` + an nft-set **fwmark** steering the peer's source into policy table 100 (`10.10.10.10 dev lo`), so ingress is dropped as a martian at the routing decision. Found via `dmesg` martians.
- **Fault 3 (CT 201)** — `tc netem loss 100%` on eth1 egress. netem drops on enqueue, *upstream of the AF_PACKET tap*, so `tcpdump` on A can't even see A's own outbound packets. Found with `tc qdisc show`.
- Persistence via `lab-faults-v2.service`; the decoy `/etc/sysctl.d/60-plant-net.conf` is overridden by `99-zz-plant-hardening.conf`, so fixing the obvious file leaves the box broken after reboot. v1 preserved as `break-v1.sh` + SOLUTIONS.md Appendix A.

### Lab 4 — Name Resolution Failure (ticket NSL-51907)
CT 206 `lab-dns-a` (dnsmasq DNS+DHCP, 10.40.40.10) + CT 207 `lab-dns-b` (DHCP client) on new isolated bridge **vmbr3**. Zone `plant.northstar.example`. Teaches the most misdiagnosed class of field problem — resolution failures presenting as network outages.
- **Fault 1** — dnsmasq bound to `127.0.0.1` **plus** an ingress DROP on port 53. The DROP is load-bearing: without it the kernel returns ICMP port-unreachable and `dig` says *refused*, teaching the wrong lesson. The lab is about **timeout ("nothing answered") vs REFUSED ("answered, said no")**.
- **Fault 2** — stale `/etc/hosts` entry; since `nsswitch.conf` is `files dns`, `getent`/apps get the wrong address while `dig` (which ignores `/etc/hosts`) returns the right one. The "but dig says it's fine" trap.
- **Fault 3** — wrong A record + `local-ttl`/`neg-ttl` 3600 in a separate later-sorting file. dnsmasq re-reads `/etc/hosts` on SIGHUP but **not** its own config, so `systemctl reload` makes a correct fix look failed.
- **DHCP containment (verified, not assumed):** dnsmasq bound only to `127.0.0.1:53`; no `dhcp-range` active under fault 1; `no-dhcp-interface` on eth0/eth1/lo; `nmap` confirms **`67/udp closed`** on the mgmt IP. Client-side, four independent brakes stop the DHCP client installing a default route (incl. the option-121 classless-static-route path) or overwriting `resolv.conf`.

### A fault that passed every check and was still inert
Lab 1 fault 2 originally used an **`iif eth1`** policy rule. It is not consulted by strict RPF: `__fib_validate_source()` builds its own flow with `oif = 0`, so `flowi4_iif` is `LOOPBACK_IFINDEX` and `fib4_rule_match()` can never match an `iif`-keyed rule. The fault did nothing — while `sysctl`, `ip rule show` and `ip route show table 100` all read exactly as intended and the script reported success.
- Caught by the Code Reviewer's kernel-source reasoning, then **confirmed empirically**: `iif` → **0 martians**; nft-set `fwmark` + `src_valid_mark` → **3 martians**.
- The suggested `iptables` mark rule **also silently failed** — `iptables` is not installed in these containers at all, so it no-ops and made the working fix look broken. Only the nft-native mark works.
- **Root lesson:** fault 3 had a *functional* postcondition (attach the qdisc, then prove packets die); fault 2 had only a *configuration* postcondition. That asymmetry is exactly why one shipped broken. A fault that cannot be observed failing is not armed.

### Review + integration fixes
Code Reviewer returned **3 CRITICAL / 7 DEFENSIVE / 6 COSMETIC**; all three CRITICALs fixed: the inert fault 2 (above); an iptables-fallback postcondition grepping `echo-request` when `iptables -S` renders `--icmp-type 8` numerically; and lab 4's `B_FALLBACK_IP=10.40.40.120` sitting **inside** the `.100–.150` DHCP pool despite a comment asserting the opposite (collision risk + it inverted the "did DHCP work?" signal). Moved to `.200`.
- **Ticket drift fixed systemically** — each ticket lived both as a heredoc inside `setup.sh` and as a `.txt`, so rebuilding faults shipped the *previous* ticket. `deploy.sh` now installs the on-disk `.txt` last for every lab; the two can no longer drift.
- `deploy.sh` `faults_live()` still probed v1 signatures, so a correctly-armed v2 lab reported `FIXED`. Now probes `tc qdisc` + `nft`.
- `lab1/setup.sh` (the reset tool) taught to clear v2 residue: nft filter + mangle tables, `rp_filter`, `src_valid_mark`, `ip rule`, table 100, qdisc.
- Host: `sch_netem` loaded + persisted via `/etc/modules-load.d/lab-fae.conf` so fault 3 gets real netem rather than the `pfifo` fallback.
- **Codex was unavailable for the second review pass** — `windows sandbox: timed out after 15000ms connecting runner pipe-in` on every exec (even `Get-Location`), so it could not read the files. Model side is healthy (auth/websocket/reachability green). `codex doctor` went `degraded → 17 ok · 0 warn · 0 fail` after fixing a duplicate agent role name (`Prompt Engineer` declared twice) and restoring the `[projects]` trust entry lost when `config.toml` was zero-filled by NTFS corruption 2026-07-16. This review was therefore **single-sided (Code Reviewer only)** — noted per the dual-review rule.

### Docs
README.md rewritten for lab 1 v2 + a full lab 4 walkthrough (incl. the four `dig` outcomes table — timeout / REFUSED / NXDOMAIN / SERVFAIL — and `getent` vs `dig` as the NSS-vs-DNS test). SOLUTIONS.md likewise, with v1 retained as Appendix A. New agent `custom-linux-networking-fae.md` authored and sharpened with this host's hard-won specifics (Sacred Invariant as Rule 1, PVE rewriting `/etc/network/interfaces` on every start, Tailscale MagicDNS poisoning container DNS, TUN passthrough, verification discipline).

## 2026-07-20

**FAE practice labs built and deployed (CT 201–205). CTF lab decommissioned to free the CTIDs. New isolated bridges vmbr1/vmbr2.**

### What was built
Three re-armable troubleshooting labs for hands-on Linux/networking practice, in `fae/` (repo) → `/root/fae/` (host):
- **lab1 — broken router** (CT 201/202, segment `10.10.10.0/24` on vmbr1): 3 layered faults — `/28` mask mismatch putting the peer outside the subnet, a scoped bogus next-hop via `10.10.10.254` (+ a `/32` so longest-prefix decides deterministically), and a `PERMANENT` poisoned ARP entry. Each found with a different tool (`ip addr` / `ip route` / `ip neigh`).
- **lab2 — tunnel failure** (CT 203/204, OpenVPN static-key over vmbr2): tunnel stays `active (running)` as a deliberate red herring. 3 faults — `ip_forward=0` on the server, deleted far-LAN return route on the client, and an MTU black-hole (`tun-mtu 1500` + `mssfix 0` + `mtu-disc yes` over a 1400 carrier) producing the classic "ping works, transfers hang". Simulated site LANs in network namespaces (`172.16.10.0/24` / `172.16.20.0/24`) so forwarding faults genuinely bite end-to-end.
- **lab3 — raw log playground** (CT 205): 11,016-line `/var/log/syslog`, 4,516-line gzipped `syslog.1.gz`, 2,778-line `auth.log` with 4 failure bursts time-correlated to the NIC-flap windows, 4 error classes in 12 clustered bursts, ~16 malformed lines across 8 types. Logrotate disabled (it would silently destroy the dataset).

### Architecture
- **Dual-homed containers.** `eth0` mgmt on vmbr0 (`192.168.10.201-205`, Tailscale-reachable) is never touched by any fault; `eth1` sits on a new **isolated** bridge (`vmbr1`/`vmbr2`, `bridge-ports none`, no host IP) where all breakage lives. Bridges added via `/etc/network/interfaces.d/lab-bridges` so `vmbr0`'s stanza was never edited.
- **Privileged + `nesting=1`**, with `/dev/net/tun` passthrough on lab2 (smoke-tested before building).
- **Re-arm by snapshot.** `lab_armed` taken post-break; `deploy.sh reset <lab>` rolls back.
- `deploy.sh` guards: `PROTECTED_IDS="100 300 900 901"` + `assert_safe_ctid` at 10 points *inside* the helpers, so a typo'd CTID cannot reach CT 300 or the VM templates.

### Review
Dual review per the standing rule. **Code Reviewer: 10 CRITICAL / 17 DEFENSIVE / 8 COSMETIC. Codex (scoped to deploy.sh + lib/common.sh): 4 CRITICAL / 5 DEFENSIVE.** All applied. Codex's first run was SIGTERM'd at the 900s cap; the retry also failed until `--skip-git-repo-check` was added (this repo is not a git repo — see [[feedback-codex-exec-nongit-repo]]).

Highlights: lab1 was **undeployable** (it aborted on a pre-existing `eth1` stanza, which PVE writes on *every* container start); a rollback backup was being written *inside* the globbed `interfaces.d/`, risking a boot-time parse failure that would have taken `eth0` down; `gen-syslog.sh` would have **destroyed the host's `/var/log/auth.log`** if run from the wrong shell (now guarded by a `/etc/pve/.version` + hostname assertion, verified by running it on Windows and watching it refuse). Codex separately caught that the mgmt guard could false-pass with a *second* default route via `eth1` — it now parses every default and requires exactly one.

### Three bugs only real deployment could find
1. **Tailscale MagicDNS inherited into containers.** `pct create` inherits the host `/etc/resolv.conf`, which Tailscale generates pointing at `100.100.100.100`. Containers aren't on the tailnet → routing fine, DNS dead, `apt` hung indefinitely at 0% CPU. Fixed with explicit `--nameserver 8.8.8.8 1.1.1.1`.
2. **`awk "{print $1}"` with double quotes** (self-inflicted while applying a *cosmetic* `grep -qw`→`-qx` tweak). Bash expanded `$1` (the role arg) before awk saw it, so the netns check never matched and lab2 silently fell back to the degraded dummy path. `bash -n` passes it — syntactically valid, semantically wrong.
3. **`pipefail` inverting `systemctl is-enabled`.** That command exits non-zero for a disabled unit *by design*; piping it into `grep` made a correctly-disabled service report as a failure. Same bug class the reviewers flagged in lab2's mgmt guard — fixing one instance did not fix the class.
4. **Key seeding never worked.** Container-side `setup.sh` read `/root/.ssh/authorized_keys`, which resolves *inside* the container (empty on a fresh build). `deploy.sh` now calls `seed_keys` from the host side automatically; `deploy.sh keys <target>` re-seeds in place.

### Verified on deploy
All 5 containers built, faults armed, `lab_armed` snapshots taken, mgmt path intact on every container (single default via `192.168.10.1 dev eth0`). Symptoms independently reproduced: A→B ping **fails**, site-to-site **fails**, both OpenVPN units report `active`. 4 SSH keys seeded to `fae` (0600, `fae`-owned) on all five.

### CTF lab decommissioned
CT 201–205 destroyed to free the CTIDs/IPs. Fully rebuildable — `ctf/` (repo) and `/root/ctf/` (host) intact: `bash /root/ctf/deploy.sh deploy all`. `ctf-lab.md` marked DECOMMISSIONED with a CTID-conflict warning. Also corrected pre-existing drift: CLAUDE.md listed four files in `plans/` when only `windows-backup-runbook.md` exists.

## 2026-07-04

**Full health diagnostic (clean) + authorized pentest (STRONG posture) + hardening pass. Logged a Jun 19 OWC enclosure re-enumeration event, confirmed the Jun 4 auto-update landed, and moved the auto-update timer to a twice-monthly cadence.**

### Diagnostic sweep (read-only)
- Full host diagnostic run via SSH: compute, storage, SMART, backups, services, network, journal. **Verdict: healthy.** Uptime 30d, load 0.21, CPU pkg 56°C / internal NVMe 40.9–51.9°C, RAM 2.2G/32G used (swap idle), 0 failed systemd units, fail2ban both jails 0 banned. Storage headroom huge: `local-lvm` thin 5.68%, `sata-vmstorage` 0.82%, pve-root 15%. Backups fresh (restic + Veeam both 0h old). CT 300 web-server up; all other guests in expected stopped states.
- **Confirmed Jun 4 02:31 bi-monthly auto-update fired successfully** (first `proxmox-monthly-update.timer` run): PVE 9.2.2 → **9.2.3**, running kernel 7.0.2-6-pve → **7.0.6-2-pve**, rebooted clean. Updated CLAUDE.md Server line to match (was stale at 9.2.2 / 7.0.2-6). Next timer fire: Thu 2026-08-06 02:36 CDT.
- 37 apt updates pending at diagnostic time (grew to 39 by the pentest, incl. `-security` OpenSSL/libssh2/urllib3 + QEMU). Auto-update cadence was changed later this same day (see the hardening pass below) to clear them sooner.

### Jun 19 07:55:54 — OWC Express 4M2 full USB re-enumeration (one-off, no data loss)
- All three enclosure drives (sdb/sdc/sdd) dropped **simultaneously** with EXT4 journal aborts + `device offline error` / `JBD2: I/O error`, then the `1e91:de83 OWC Express 4M2` bridge re-enumerated on the USB bus **8 seconds later** (07:56:02) and all three re-attached (`usb 2-4: New USB device found ... Product: Express 4M2`).
- **Diagnosis: enclosure/USB-link/power blip, NOT drive failure** — a single drive dying can't take its two neighbors offline in the same instant, and the recovery was a whole-bridge re-enumeration. `x-systemd.automount,nofail` self-healed the mounts; backups have run fresh every 30 min since.
- **One-off**: only such event in the entire journal history, zero recurrence in the 15 days since. Consistent with the 2026-05-22 stress-test pass (0 bridge resets). If it recurs, suspect USB-C cable/port or enclosure PSU before the drives.
- **Known monitoring gap surfaced**: the OWC bridge does not pass SMART through even with `-d sat` (`unsupported scsi opcode`), so sdb/sdc/sdd have no wear/reallocation telemetry. `backup-health-check.sh`'s USB-reset/IO-event watch is the compensating control (and is what would have flagged this event had it been inside the 24h window). Internal NVMe (3% used) + SATA SSD (SMART PASSED) unaffected.

### Authorized penetration test — verdict: STRONG (well-hardened)
- Scope: Proxmox host `192.168.10.147` + CT 300 internal web server `192.168.10.220`. Intensity: recon + enum + authenticated read-only hardening audit (no brute-force, no exploitation). Ran cleanly during a live Veeam backup — no interference, no fail2ban bans. Conducted via the Penetration Tester agent; every finding re-verified against the host before acceptance.
- **0 Critical, 0 High.** Positive controls confirmed: SMB firewalled to `lo`+`tailscale0`, CT 300 nginx binds localhost-only behind an outbound Cloudflare Tunnel (zero network web surface), SSH key-only w/ post-quantum KEX, TLS 1.2/1.3-only on 8006, clean accounts/filesystem, fail2ban active.
- Findings: **M1** no web-UI 2FA (single-factor root@pam on 8006); **M2** 39 pending updates incl. `-security` OpenSSL/QEMU; **M3** `claude-mcp` API token has privsep disabled (root-equivalent) + MCP `exec_command` = remote root; **L1** weak SSH MACs offered (hmac-sha1/umac-64); **L2** pve-firewall disabled + SPICE 3128 exposed beyond intent; **L3** procmail SUID+SGID root (legacy); **L4** web UI missing security headers.

### Hardening pass (remediation)
- **Auto-update cadence: bi-monthly → semi-monthly.** `proxmox-monthly-update.timer` OnCalendar `Thu *-2,4,6,8,10,12-1..7` → `*-*-06,20 02:30:00` (6th & 20th of every month; 6/yr → 24/yr) to cut the M2 patch-latency window. Code-Reviewed (clean, deploy-ready) before deploy. Next fire **Mon 2026-07-06 02:36 CDT**. Unit filename left as `proxmox-monthly-update.*` (now a mild misnomer — rename would cascade across docs/paths for no functional gain).
  - **Gotcha logged**: `daemon-reload` after the schedule change triggered an immediate `Persistent=true` catch-up run (the new schedule's Jun 20 occurrence post-dated the last recorded Jun 4 run, so systemd saw a "missed" elapse). The pre-flight gate correctly aborted it at the active-SMB check — no snapshots, no apt — and the failed unit state was `reset-failed`. See [[feedback-systemd-persistent-timer-catchup]].
- **L1** — sshd MACs restricted to strong ETM set (`hmac-sha2-512/256-etm`, `umac-128-etm`) via new drop-in `/etc/ssh/sshd_config.d/10-hardening.conf`; validated with `sshd -t`, reloaded (not restarted). Verified effective.
- **L2** — `spiceproxy.service` `disable --now`; port 3128 no longer listening. SSH 22 + web UI 8006 confirmed intact. noVNC console (via 8006) unaffected.
- **L3** — stripped SUID+SGID off `/usr/bin/procmail` (`-rwsr-sr-x` → `-rwxr-xr-x`).
- **M3a (token) — DONE.** (1) Local `.env` ACL locked to `Gavin` + `SYSTEM` only via `icacls /inheritance:r` — removed a `CodexSandboxUsers:(RX)` read grant. (2) **Rotated + de-privileged the API token**: mapped all 18 MCP tools → 14 use the REST token (need only `VM.Audit VM.PowerMgmt VM.Snapshot VM.Snapshot.Rollback Sys.Audit Datastore.Audit`), 4 use root SSH. Created custom role `ClaudeMCP` with exactly those 6 privs; re-minted the token with **privsep 1** (was 0 = root-equivalent), preserved the existing ~2026-10-16 expiry (the naive rotate would have removed it → never-expire); granted `ClaudeMCP @ /`. New secret written to `.env` (never printed). Verified: token authenticates + lists VMs (VM.Audit OK), and `/access/permissions` returns exactly the 6 privs at `/` — root inheritance gone. **Any Claude Code session with the Proxmox MCP loaded must restart** to pick up the new secret (old secret is now invalid).
  - **M3b (SSH root path) — OPEN / tracked separately.** The MCP server's `exec_command` + 3 docker tools hold passwordless root SSH to the host — a separate credential (SSH key) that no ACL scopes, and the larger root-equiv blast radius. Mitigation is a design change (restricted shell / command allowlist / dedicated non-root sudo user for docker), not a quick tweak. Also still open: shortening the token expiry further and locking the Pi-side secrets — deferred to a planned window.
- **M1** — TOTP 2FA enabled for `root@pam` via web UI (Datacenter → Permissions → Two Factor). **Verified** via `pvesh get /access/tfa`: two factors registered — `totp` (desc `root-phone`) + `recovery` keys; not locked. API tokens bypass 2FA by design, so MCP/OpenClaw automation unaffected.
- **L4** — **not applied by design.** pveproxy (8006) has no supported custom-header mechanism; the only paths are a reverse proxy or a Perl source patch (which the pending pve-manager 9.2.4 update would overwrite). Residual clickjacking risk on a LAN-only admin UI is negligible once access is restricted + 2FA is on — accepted.

## 2026-05-23

**Proxmox 9.1.1 → 9.2.2 upgrade; backup-health-check.sh patched; bi-monthly auto-update automation deployed.**

### Host upgrade
- Manual `apt full-upgrade` from PVE 9.1.1 / kernel 6.17.2-1-pve → PVE 9.2.2 / kernel 7.0.2-6-pve. 169 packages. Pre-flight snapshots of CT 100/201–205/300 + VM 100; `/etc/{pve,network,samba,grub,nftables.d}` backed up to `/root/preupgrade-2026-05-23/`. `--force-confold --force-confdef` preserved sshd_config, smb.conf, grub.cmdline (`usb-storage.quirks=174c:0c17:u` carried over — dead code on OWC, harmless).
- New kernels installed alongside running 6.17.2: `proxmox-kernel-6.17.13-11` (latest 6.17 series) + `proxmox-kernel-7.0.2-6` (new 9.2 default). GRUB picks 7.0.2-6 by default; 6.17.13-11 available under Advanced options as fallback.
- **Repo correction**: discovered the host had been on the enterprise repos (`enterprise.proxmox.com`) since install — 7+ weeks without PVE package updates (only Debian base/security). Disabled `pve-enterprise.sources` and `ceph.sources` (renamed `.disabled`), added `pve-no-subscription.sources`. Ceph repo left disabled (single-node, no Ceph in use).
- Post-reboot: CT 300 + Tailscale + Samba + nftables `samba_lock` + backup-health-check.timer + dfwagentops.com all back automatically. HTTP 200 in 98ms.

### `backup-health-check.sh` bug fixes (surfaced by the upgrade)
- **Bug 1 — autofs+ext4 stacking**: post-reboot run failed with `fstype='autofs\next4'`. Either kernel 7.0 or util-linux/systemd changed how stacked `x-systemd.automount`+ext4 mounts are reported. Fix: `findmnt -t ext4 ... | head -1` filters to ext4 entries and inoculates against future multi-line-output regressions. (Code Reviewer CRITICAL caught the `| head -1` defensive guard.)
- **Bug 2 — find/sort/head pipefail masking timeout**: `newest=$(timeout 60 find ... | sort -rn | head -1)` could false-pass after `timeout` killed `find` mid-scan. With `pipefail`, `sort` returns SIGPIPE 141 when `head -1` closes early, mass overwriting find's 124 timeout exit. Restructured to capture `find` exit status separately, then sort/head on already-captured data. (Codex caught.)
- Old script backed up to `/usr/local/sbin/backup-health-check.sh.bak-20260523`. Post-fix re-run: EXIT=0 clean.

### `proxmox-monthly-update.sh` — bi-monthly automated upgrade
- New script `scripts/proxmox-monthly-update.sh` (355 lines) deployed to `/usr/local/sbin/`.
- Phases: (1) pre-flight — /boot >500MB, /var >5GB, backup-health-check passes, no vzdump (via flock on `/var/run/vzdump.lock`), no active SMB clients (smbstatus data-row regex), no in-progress Proxmox cluster tasks; (2) snapshot all CTs/VMs (skip templates) as `auto_update_YYYY_MM` + `/etc` backup to `/root/preupgrade-DATE/`; (3) `apt full-upgrade -y --force-confold --force-confdef` (no internal `timeout` wrapper — systemd unit owns the cap); (4) reboot **only if** running kernel ≠ latest installed `proxmox-kernel-*-pve-signed` (kernel-version-compare via `dpkg-query | sort -V`, since `update-notifier-common` is NOT installed on stock Proxmox — `/var/run/reboot-required` would never be created); (5) cleanup `auto_update_*` snapshots older than 60 days, skipped if reboot pending.
- `--dry-run` mode runs pre-flight + `apt update` + `apt list --upgradable` without snapshots or upgrades.
- Reviews: Code Reviewer (2 CRITICAL + 4 DEFENSIVE — applied PIPESTATUS branching, vzdump flock check, kernel-version reboot detection, robust smbstatus regex) + Codex (3 more CRITICAL + 5 DEFENSIVE — applied pct/qm/smbstatus/pvesh fail-closed wrappers, shutdown PIPESTATUS, dpkg-query ii filter, apt list rc check, removed internal apt timeout in favor of systemd's).
- systemd unit `proxmox-monthly-update.service` (`Type=oneshot`, `TimeoutStartSec=5400`, `KillSignal=SIGINT`, `TimeoutStopSec=1800`, `AssertPathExists`/`AssertFileIsExecutable` so a missing script fails LOUDLY, `After=network-online.target tailscaled smbd pve-cluster`).
- systemd timer `proxmox-monthly-update.timer` — `OnCalendar=Thu *-2,4,6,8,10,12-1..7 02:30:00 RandomizedDelaySec=600 Persistent=true`. **First fire: Thu 2026-06-04 02:30:33 CDT**, then Aug 6, Oct 1, Dec 3, Feb 4, Apr 1...
- Schedule chosen 02:30 not 02:00 to dodge top-of-hour restic backups — verified the gate trips on an active restic SMB session during live-test at 11:12 CDT today (exactly the failure class the gate is designed to catch).
- Unit files committed at `systemd/proxmox-monthly-update.{service,timer}`. Reports to `/var/log/proxmox-monthly-update.log` + journal (`journalctl -u proxmox-monthly-update`).

## 2026-05-22

**OWC Express 4M2 enclosure validated and brought into service; backups migrated off internal SATA.**

- Replacement enclosure connected: **OWC Express 4M2** — 4-bay NVMe, USB-C 3.2 Gen 2 (USB ID `1e91:de83`). The 3 NVMe sticks from the dead ASMedia unit moved into it; 4th bay free.
- Write-verify stress test (`scripts/owc-stress-test.sh`): 30GB sustained write + full readback verified against an in-flight seed checksum. Result: **0 bridge resets, 0 I/O errors**, ~520 MB/s write / ~715 MB/s read. Decisive pass (the ASMedia couldn't survive a 2GB read).
- Test script was Code-Reviewed before running — caught a silent-pass bug (failed verify didn't `exit 1`) and an I/O-error-masking pipeline; both fixed before deployment.
- 3 OWC drives reformatted ext4 with labels `fast-tier` (256GB), `backup-files` (500GB), `backup-images` (512GB).
- fstab USB entries restored to `x-systemd.automount,nofail` (self-heal re-enabled — safe again with a reliable enclosure).
- Migrated off the cramped 200GB internal SATA partition onto the OWC: restic repo (2.7GB) → `/mnt/backup-files/restic/`; full Veeam chain (197GB — 177GB full + 2 incrementals + metadata) → `/mnt/backup-images/Window-Backup/`. Byte-exact verified.
- Samba shares (`backup-files`, `backup-images`) re-pointed to the OWC paths; share names unchanged so Windows configs keep working.
- Capacity constraint resolved — OWC drives have room for a full Veeam chain plus proper retention.
- Repo reorganized: added `scripts/` directory; `owc-stress-test.sh` lives there as a reusable enclosure-validation tool.
- Added `backup-health-check.sh` (Code-Reviewed — caught a critical `findmnt --target` bug that would falsely report a missing drive as healthy) + `backup-health-check.timer` running daily ~09:00. Checks mounts, free space, restic/Veeam freshness, and USB errors; exit codes feed OpenClaw alerting. Verified restic-backup.ps1 already prunes correctly (`forget --keep-* --prune`).

## 2026-05-20

**USB enclosure RMA'd; backups rearchitected to internal SATA.**

- Phase 2 fault-isolation testing (moving drives between bays) confirmed all three NVMe sticks are healthy; the ASMedia ASM246X bridge silicon is intermittently bad across multiple channels — which channel fails varies between sessions. Cannot be trusted in any bay.
- $200 enclosure returned to Amazon (within 30-day window from 2026-04-29 purchase).
- 3 NVMe drives (256GB + 2×512GB) set aside as spares.
- Samba shares (`backup-files`, `backup-images`) re-pointed at internal SATA: `/mnt/pve-backups/windows-backups/{restic,veeam}/` (gavin:gavin 0750). Share names unchanged → Windows cmdkey / Task Scheduler / Veeam `Z:` mapping kept working with zero reconfiguration.
- Restic repo re-initialized fresh (old repo on dead sdc treated as lost; source data intact on Windows).
- Veeam reconfigured with "keep last 1 full" retention — the 200GB partition cannot hold two ~143GB fulls simultaneously.
- USB mountpoints (`/mnt/{backup-files,backup-images,fast-tier}`) kept as empty `noauto` placeholders for future use.

## 2026-05-19

**USB enclosure failures + recovery; UAS quirk added; Veeam image salvaged.**

- sdc threw real I/O errors under read AND write; each error reset the whole USB bridge and wedged the Proxmox host into a D-state cascade (`usb-storage`, `jbd2/sdc-8`, `flush-8:32` stuck; load → 11+). Took the production host down twice in one day.
- Surgical wedge-break procedure proven (works without rebooting the host):
  ```bash
  systemctl stop smbd --no-block
  echo 0 > /sys/bus/usb/devices/2-4/authorized  # D-state clears in seconds
  umount -l /mnt/backup-files /mnt/backup-images /mnt/fast-tier
  ```
- Veeam 143GB bare-metal image salvaged from sdd (healthy drive) → `/mnt/pve-backups/veeam-salvage-20260519/` (byte-exact verified, zero bridge resets during the 143GB read).
- UAS kernel quirk added: `usb-storage.quirks=174c:0c17:u` in `/etc/default/grub` → grub.cfg. Forces the stable BOT driver instead of UAS. Downgraded the failure mode from full-enclosure-drop to reset-loop but did NOT fix the underlying sdc fault.
- Host rebooted to apply quirk; uptime had been 48 days.
- Enclosure defanged: fstab entries → `noauto,nofail`; device deauthorized via sysfs.
- Config backups left at: `/etc/default/grub.bak.preuas-20260519`, `/etc/fstab.bak.{preautomount,prenoauto}-20260519`, `/etc/samba/smb.conf.bak.preinternalmove-20260520`.

## 2026-05-18

**UAS bus drop — 33h silent backup outage.**

- ASMedia bridge dropped the whole enclosure off the USB bus at ~08:44 during a Veeam write.
- Enclosure re-enumerated minutes later but `nofail` fstab provided no auto-remount.
- All three mounts stayed silently unmounted for ~33h; Samba served empty bare mountpoints; hourly restic task failed every run with "unable to open repository".
- Discovered next morning by OpenClaw alerting + investigation.

## 2026-04-29

**Windows backup infrastructure built; external USB-C enclosure added.**

- ASMedia ASM246X 3-bay USB 3.2 Gen 2 NVMe enclosure (USB ID `174c:0c17`) connected with 3 NVMe sticks (256GB + 2× 512GB).
- Intel Optane H10 cache half (27.3GB nvme1n1) — RST metadata wiped, ext4-formatted, mounted as `/mnt/scratch`, registered with Proxmox as `scratch` storage (ISOs/snippets fast tier). `nofail` so a future Optane death won't block boot.
- USB drives formatted ext4 with LABELs (`fast-tier`, `backup-files`, `backup-images`).
- Samba 4.22 installed (Debian 13 package). Standalone server, SMB2+ minimum, signing required, no printers. Two shares (`backup-files`, `backup-images`) owned `gavin:gavin` 0750.
- nftables `samba_lock` table restricts TCP 139/445 to `lo` + `tailscale0` only (LAN-side requests dropped). Persistence via `samba-lock.service` systemd unit.
- `nmbd` disabled (NetBIOS broadcasts don't traverse Tailscale); `samba-ad-dc` disabled (auto-enabled by Debian 13 package, unused in standalone mode).
- Windows side: cmdkey credential added for `100.81.116.89`; restic + Veeam Agent Free configured to write over SMB.

## 2026-04-17

**Security hardening + Tailscale SSH disabled.**

- Tailscale SSH (`--ssh=false`) disabled on Proxmox. Reason: TS SSH + ACL `check` mode required browser re-auth that cron couldn't satisfy, breaking Pi automation jobs. Single auth path (OpenSSH keys) is simpler and more reliable.
- All SSH access now goes through OpenSSH with key auth (Windows, Pi, OpenClaw container).
- CT 300 (dfwagentops.com) hardened: nginx rate limits, `server_tokens off`, slow-loris timeouts, `cloudflared` moved to non-root user, systemd unit hardening (ProtectSystem, NoNewPrivileges, etc.).
- Proxmox `sshd_config`: `PermitRootLogin prohibit-password`, `AllowUsers root`, `PasswordAuthentication no`.

## 2026-04-08

**VM templates built for OpenClaw client deployments.**

- Template 900 (`staging-openclaw-template`, 512MB / 8GB) — temporary client testing.
- Template 901 (`managed-openclaw-template`, 1GB / 20GB) — persistent managed hosting.
- Both built from Debian 12 genericcloud qcow2. Include Docker 29, Node 20 LTS, Tailscale, UFW, QEMU guest agent, OpenClaw starter-kit placeholder, cloud-init.
- Managed template adds unattended-upgrades, Docker log rotation (10MB × 3), system log rotation for OpenClaw logs.
- Management scripts written to `/root/dfwagentops/`: `clone-staging.sh`, `teardown-staging.sh`, `provision-client.sh`, `client-status.sh`.

## 2026-03-31

**Proxmox initial setup; CTF lab deployed.**

- Proxmox VE 9.1.1 installed on HP Laptop 15-dw3xxx (i3-1115G4, 32GB RAM).
- Internal Intel NVMe 477GB partitioned: pve-root (96GB) + pve-data LVM-thin (~349GB, `local-lvm`).
- WD Blue SATA SSD 932GB partitioned: sda1 200GB ext4 → `sata-backups`; sda2 731GB LVM-thin → `sata-vmstorage`.
- 5 LXC containers (201–205) deployed for the CTF lab: web-exploit, linux-privesc, crypto-forensics, network-recon, scoreboard. 13 flags / 2500 points total.
- VM 100 (`ubuntu-target`) preexisting with OWASP Juice Shop in Docker.
- API token `root@pam!claude-mcp` created with `privsep=0`.
- MCP server written in TypeScript (18 tools wrapping the Proxmox REST API + SSH).
