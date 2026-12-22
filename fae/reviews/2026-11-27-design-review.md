# FAE practice labs: blind design-quality review (2026-11-27)
Read-only; nothing changed. Live: all 7 CTs running, snapshots present, mgmt OK, faults armed (lab 3 n/a).
## Scorecard (P = pass, ~ = partial, F = fail, - = n/a)
| Bar item | Lab1 | Lab2 | Lab3 | Lab4 | Reason (non-revealing) |
|---|---|---|---|---|---|
| Objective + mapped job skill | ~ | ~ | P | ~ | Stated only in a "why this matters" note after the fact, not up front |
| Symptoms-only, realistic ticket | ~ | ~ | - | ~ | Lab1/Lab4: narrative contains a clue that points at a layer. Lab2: the symptoms fit only part of the fault stack |
| Layered faults, each deducible | ~ | P | - | ~ | Lab1: one evidence trail is fragile. Lab4: one fix path needs info that exists only in the build script |
| Faults on isolated side only | P | P | - | P | Guards check config state, not reachability from outside the guest |
| Idempotent setup/break, clean re-arm | ~ | ~ | P | ~ | Idempotent, but `reset` never confirms the faults are actually armed again |
| Persistence matches ticket scope | ~ | P | - | ~ | Lab1/Lab4 persist via a lab-owned injector, not a realistic config source |
| Verification (fault present/absent) | ~ | ~ | F | ~ | Only a one-signature-per-box status column; no verify script, no falsification run. Lab3 has no answer key |
| Difficulty rubric + time-box | F | F | F | F | Absent from every lab doc (exists only in the coach skill) |
| Hint ladder authored in SOLUTIONS | F | F | ~ | F | Ladders live in README (spoils the lab), not 4 rungs, none in SOLUTIONS |
| Docs current | ~ | ~ | ~ | ~ | design-spec predates Lab4 and the current Lab1 fault set; SOLUTIONS banner points to README hints |
| Repo == deployed | P | P | P | P | All scripts and tickets byte-identical; only README/SOLUTIONS differ (see below) |
## Cross-cutting issues
1. README carries per-lab "where to start" commands and spoiler-grade hints. That contradicts "README has no spoilers" and burns every lab for anyone who opens it. Highest-value fix.
2. `deploy.sh status` FAULTS column checks one signature per box. It can read FIXED while other faults remain, and the README tells the learner to treat it as the done-signal. It is a fix oracle, not verification.
3. No automated per-fault present/absent check and no falsification run exist anywhere. There is no fae/tests dir (the host scripts have one).
4. No difficulty score or time-box in any lab doc; only the coach skill knows the 60/90 min defaults.
5. The break/setup scripts and the injector artefacts stay in the guests (/root and system dirs) and are findable by name. fae has full sudo with a documented password, so "don't peek" is the only protection.
6. Mgmt guards verify local state only. Lab2's in-guest guard is weaker than the host-side `assert_mgmt_intact` (no "exactly one default" check). Nothing proves mgmt still works from outside after a break.
7. `reset` does not run the fault-live check afterwards, so a silently un-armed lab can be handed out.
8. All scripts pass `bash -n`; shellcheck shows warnings only (unused vars, one latent scoping hazard in deploy.sh).
## Repo vs deployed drift
Scripts, tickets, deploy.sh and common.sh: identical (sha256, all files). README.md and SOLUTIONS.md differ: deployed copies are older (2026-07-21) than the repo (2026-07-23). Differences are a removed key-setup subsection and a reworded note. Deploy the docs when convenient; low risk.
## Gap analysis
Covered (by lab title): L3 reachability, VPN tunnel, log forensics, name resolution + DHCP.
Not covered: firewall/NAT/port-forward, service/systemd failures, VLAN tagging, performance/saturation, packet-capture analysis, DHCP relay, routing-protocol adjacency, NTP/clock vs TLS.
Top 3 next labs:
1. Firewall/NAT/port-forward (3 CTs: client, gateway, server). Skill: stateful filtering, NAT, conntrack. Tool classes: ruleset, counters, capture. Difficulty 3/5, 60 min. Fits LXC, no new infra beyond one bridge.
2. Service/systemd failure (1 CT). Skill: unit dependencies, overrides, resource limits, journal triage. Difficulty 2-3/5, 45-60 min. Cheapest to build, highest day-to-day FAE value.
3. VLAN tagging (3 CTs plus one VLAN-aware isolated bridge). Skill: trunk/access, tag mismatch, native VLAN. Difficulty 3/5, 60-75 min.
Notes: NTP/clock-vs-TLS needs a small VM (shared kernel clock), so defer it. A pcap-analysis lab needs no infra.
## Recommended fixes, ranked by value
1. Move hints and "where to start" out of README. Author a 4-rung ladder per fault in SOLUTIONS. Keep README to access/rules.
2. Write one `verify.sh <lab>` (fault present after break, absent after reference fix, per fault). Add a falsification run, and call it from `reset` so re-arm is confirmed.
3. Make `status` report per-fault, not per-box, or relabel the column so it cannot be read as "solved".
4. Add objective, difficulty (1-5) and time-box to each lab's README block and ticket header.
5. Tighten tickets: remove the layer-pointing clues (Lab1, Lab4) and align Lab2 symptoms with its full fault stack.
6. Review Lab4's fix path for info that lives only in the build script, and Lab1's fragile evidence trail.
7. Replace lab-owned injector persistence (Lab1, Lab4) with persistence in realistic config sources, or document it as intended.
8. Rename or hide in-guest break/setup scripts and injector artefacts (or remove them after arming).
9. Sync the repo README/SOLUTIONS to the pve copy, refresh design-spec, and upgrade Lab2's guard to match `assert_mgmt_intact`.
10. Add a Lab3 answer key (expected classes, counts, burst windows) so the parser can be checked without opening the reference solution.
Spoiler appendix (open only after practising, or when implementing): /tmp/claude-1000/-home-gavin-Projects-proxmox/f212deb1-b801-4fb9-b185-7f3c2aa68820/scratchpad/review-fae-spoilers.md
