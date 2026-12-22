# CTF lab review, points verdict, web-flag rotation (staged, NOT deployed)
Static review only. No flag value or password was printed. Helper files: scratchpad/review-ctf-*.py.

## A. Scorecard (P=pass, ~=partial, F=fail). Bar items: 1 objective+id, 2 story, 3 single path/shortcuts, 4 no guessing, 5 points vs rubric, 6 hints w/ cost, 7 flag shape/readable-only-via-path, 8 writeup, 9 solve script + idempotent setup, 10 safety, 11 scoreboard reg, 12 playtest
| Flag (CT) | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| SQLi E (211) | ~ | P | ~ | P | P | ~ | ~ | ~ | ~ | P | P | F |
| Stored XSS M (211) | ~ | P | ~ | ~ | ~ | ~ | ~ | ~ | ~ | P | P | F |
| SSRF H (211) | ~ | P | ~ | ~ | ~ | ~ | ~ | ~ | ~ | P | P | F |
| SUID E (212) | ~ | P | F | P | P | ~ | ~ | ~ | ~ | P | P | F |
| Cron M (212) | ~ | P | F | P | P | ~ | ~ | ~ | ~ | P | P | F |
| Sudo M (212) | ~ | P | F | P | P | ~ | ~ | ~ | ~ | P | P | F |
| Writable passwd H (212) | ~ | P | F | ~ | ~ | ~ | ~ | ~ | ~ | P | P | F |
| Base64 E (213) | ~ | ~ | P | P | P | ~ | ~ | ~ | ~ | P | P | F |
| Stego M (213) | ~ | ~ | ~ | P | ~ | ~ | ~ | ~ | ~ | P | P | F |
| Log+XOR H (213) | ~ | P | P | P | P | ~ | ~ | ~ | ~ | P | P | F |
| Anon FTP E (214) | ~ | P | P | P | P | ~ | ~ | ~ | ~ | P | P | F |
| Hidden port M (214) | ~ | P | P | ~ | P | ~ | ~ | ~ | ~ | P | P | F |
| Port knocking H (214) | ~ | P | ~ | ~ | P | ~ | ~ | ~ | ~ | P | P | F |
Column reasons (apply across rows):
- 1: labels name the technique but no ATT&CK/OWASP id exists anywhere under ctf/ (0 hits). All ~.
- 6: hints exist only as 3 free category-level lines on the scoreboard plus free hint files in CT 213; no per-flag ladder, no costs, no ledger. Rubric wants 4 per flag with 10/20/35/60 percent costs.
- 7: shapes are consistent, but values are word-like phrases (not random), repeated in 2-3 repo files (setup, scoreboard, SOLUTIONS) and in every container /root/flags.txt plus the left-behind /root/setup.sh. Anyone with root in a CT reads all that CT's flags.
- 8: SOLUTIONS.md has steps, but no evidence-per-step, real-world fix or technique id. Mostly ~.
- 9: no solve scripts and no expected.sha256 anywhere. Setup scripts: set -euo pipefail, root check, guarded useradd, self-checks (good). Idempotency is only partial: web re-run does not restart services, so new code is not loaded (see C4); privesc appends to /etc/crontab only if absent (fine).
- 10: all 5 CTs verified unprivileged=1, no features/nesting, static IPs (pct config). Nothing needs outbound at solve time. Pass.
- 11: all 13 registered, 13 unique, every points value matches its tier. Banner/summary total was wrong (see B).
- 12: no playtest record in repo. F for all.
- 5 Stego: tool one-liner class (single standard utility) so rubric likely Easy, not Medium. Check in playtest.
- 3 Writable passwd: the weakest isolation of the four root flags (see risk 1).

## Top shortcuts / risks (abstract)
1. CT 212: every privesc flag is a root-only file in the same directory, so ANY one root escalation reads all four. Only the first escalation is the real challenge; the other 3 flags add points for free. Highest-value fix: gate each later flag behind its own path (different owner/file/service user).
2. CT 211: the SSRF fetcher accepts the file scheme, which is arbitrary local file read as the service user. It reaches the app source, DB and cookie file, so it can bypass the SQLi and XSS objectives. Restrict to http(s) with the internal host as the only intended target, and move the other flags out of the service user's read reach.
3. CT 215: unauthenticated POST /reset wipes every capture (reachable by any lab host). Also no rate limit on /submit. Gate or remove /reset.
4. Hint files in CT 213 are free and sit beside the evidence, so there is no hint cost for that category.
5. Scoreboard stores flag text in clear in app.py and ctf.db; a captured-row keyed on text means a rotation must remap rows (see C).
6. Every container root password is shared lab-wide; any challenge reading it elsewhere is a pivot (not found being reused in a challenge path).

## B. Points verdict: DATA IS RIGHT, 2600
- FLAG_LOOKUP: 13 flags, 13 unique. Tiers: 4 Easy x100 = 400, 5 Medium x200 = 1000, 4 Hard x300 = 1200. Sum = 2600. No flag's points disagree with its tier, so no stop condition.
- The stated 2500 was wrong everywhere (the text-only grep also hid the Hard "Writable passwd" row).
- Changed (2500 -> 2600): ctf-lab.md:5; ctf/scoreboard/setup.sh:134 (comment), :638 (banner text), :798 (install summary echo); ctf/README.md:3 and :48; ctf/SOLUTIONS.md:7; ctf-lab-post-brief.md:33 and :95. bash -n passes. Live scoreboard footer shows 2500 until CT 215 setup is re-run (the live "Total Possible" tile is already computed, so correct).
- NOT changed (per instructions): /home/gavin/Projects/proxmox/CLAUDE.md line 89 and /home/gavin/Projects/proxmox/AGENTS.md line 91: change `13 flags / 2500 points` to `13 flags / 2600 points`.
- Left alone: CHANGELOG.md lines 365, 595 (dated history); .claude/skills/ctf-lab-coach/references/gap-analysis.md line 15 still says docs/banner say 2500 (now stale, update when convenient).

## C. Rotation of the 3 web flags
Holders (count): repo: ctf/challenges/web-exploit/setup.sh 2/3/3, ctf/scoreboard/setup.sh 1/1/1, ctf/SOLUTIONS.md 3/3/3 (flag1/2/3). ctf-lab.md: 0. pve /root/ctf: web-exploit/setup.sh and scoreboard/setup.sh only (SOLUTIONS.md not on pve). CT 211: /opt/ctf/webapp/{app.py,internal_service.py,database.db,admin_cookie.txt}, /root/flags.txt, /root/setup.sh, /etc/ctf_internal_flag.txt. CT 215: /opt/scoreboard/{app.py,ctf.db,__pycache__ pyc}, /root/setup.sh.
Done: 3 new values via secrets, same prefix and per-position character class (lowercase/digit/underscore), length identical, unique vs all 13. Masked proof: old = 0 hits everywhere; new counts equal the old counts per file; shape preserved; lookup still 13 entries; bash -n OK.
Review skip (logged): value substitution is pure data, exempt from dual review per Gavin's rules. No logic changed in the repo except the display-only total edits in B (strings/comment). The two helper scripts below are NOT in the repo and are unreviewed: they are tiny, read the lookup, and never print values.
Live facts: ctf.db has 3 captures, all category web. captures.flag is UNIQUE text and the score is a SUM over rows, so after rotation, old-text rows stay and a re-submit of the new value would add a SECOND row (double points) unless remapped. CT 211 and CT 215 services do NOT reload on re-run (`enable --now` is a no-op for running units), so explicit restarts are required. The scoreboard setup does NOT wipe ctf.db (CREATE IF NOT EXISTS); only a destroy/redeploy of CT 215 or POST /reset does.
Least disruption: re-run setup in place for 211 (about 1 to 2 min web downtime; its DB is recreated by design, which is fine) and for 215 (captures kept). Do NOT use `deploy.sh reset` (destroys and recreates the CT, 215 would lose ctf.db). Note deploy.sh `deploy <key>` on an existing CT only prompts to destroy; it has no in-place mode, hence manual push+exec.
Ordered commands (run on pve, as root; S=/tmp/claude-1000/-home-gavin-Projects-proxmox/f212deb1-b801-4fb9-b185-7f3c2aa68820/scratchpad):
0. Backups: `cp -a /root/ctf /root/ctf.bak-$(date +%Y%m%d-%H%M)`; `pct snapshot 211 pre_rotate; pct snapshot 215 pre_rotate`; `pct exec 215 -- cp -a /opt/scoreboard/ctf.db /root/ctf.db.pre-rotate`
1. From NPB7 stage: `scp /home/gavin/Projects/proxmox/ctf/challenges/web-exploit/setup.sh proxmox-pve:/root/ctf-new-web.sh`; `scp /home/gavin/Projects/proxmox/ctf/scoreboard/setup.sh proxmox-pve:/root/ctf-new-sb.sh`; scp both $S/review-ctf-remap.py and $S/review-ctf-verify.py to pve /root/. Compare `sha256sum` local vs pve (hashes only).
2. Remap captures FIRST (old values come from the backed-up old scoreboard script): `python3 /root/review-ctf-remap.py /root/ctf/scoreboard/setup.sh /root/ctf-new-sb.sh --dry` (expect 1 row per flag that was captured; 0 for uncaptured), then again without --dry.
3. Install: `install -m 755 /root/ctf-new-web.sh /root/ctf/challenges/web-exploit/setup.sh; install -m 755 /root/ctf-new-sb.sh /root/ctf/scoreboard/setup.sh`
4. CT 211: `pct push 211 /root/ctf/challenges/web-exploit/setup.sh /root/setup.sh --perms 755 && pct exec 211 -- bash /root/setup.sh && pct exec 211 -- systemctl restart ctf-webapp ctf-internal`
5. CT 215: `pct push 215 /root/ctf/scoreboard/setup.sh /root/setup.sh --perms 755 && pct exec 215 -- bash /root/setup.sh && pct exec 215 -- systemctl restart scoreboard`
6. Verify: `python3 /root/review-ctf-verify.py /root/ctf-new-sb.sh`. Expect: every source tokens 1 (root_flags_txt 3), in_lookup equal, `container flags == scoreboard lookup: True`, `app.py == intended setup.sh: True`, all three `started after ... modified: True`. It prints only 12-hex hash prefixes. (The script was run read-only against the current OLD state and printed True/True, so the method works.) Also confirm `curl -s http://192.168.10.215/status` still shows the same captured_count and score.
Rollback: `pct rollback 211 pre_rotate; pct rollback 215 pre_rotate` (restores both flags and ctf.db), plus `rm -rf /root/ctf && mv /root/ctf.bak-<stamp> /root/ctf`; restore captures alone with `pct exec 215 -- cp -a /root/ctf.db.pre-rotate /opt/scoreboard/ctf.db && pct exec 215 -- systemctl restart scoreboard`. Revert repo values only from your VCS history, since the old values are in no other file. Delete the snapshots after you are satisfied (`pct delsnapshot <id> pre_rotate`).

## Open issues
- Playtest and solve scripts do not exist for any flag (items 9, 12).
- Hint ladder and costs unimplemented (6); ATT&CK/OWASP ids missing (1).
- Shortcut risks 1-3 above want a design decision from Gavin before any fix.
- /root/setup.sh and /root/flags.txt in each CT hold all of that CT's flags; consider removing /root/setup.sh after deploy.
- deploy.sh passes the shared root password in the pct create args (visible in process list on pve); low risk, noted only.
