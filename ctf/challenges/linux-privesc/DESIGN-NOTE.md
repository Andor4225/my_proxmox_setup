# CT 212 linux-privesc: flag isolation design

Problem (design review 2026-11-27): all four flags were root-only files in `/root`, with an
all-flags answer file beside them, so the first exercise solved paid out all four.

Design: each exercise yields only its own flag, tiers and points unchanged.

| Flag | Tier | Misconfiguration runs as | Flag owner / mode | Reaches root? |
|---|---|---|---|---|
| 1 | Easy 100 | `statsvc` (owner of the SUID tool) | `statsvc` 0400 `/var/lib/statsvc/flag1.txt` | no |
| 2 | Medium 200 | `bkpsvc` (cron job user) | `bkpsvc` 0400 `/var/lib/bkpsvc/flag2.txt` | no |
| 3 | Medium 200 | `appsvc` (sudo runas target) | `appsvc` 0400 `/var/lib/appsvc/flag3.txt` | no |
| 4 | Hard 300 | root (writable account database) | `root` 0400 `/root/flag4.txt` | yes (intended) |

Rules the setup enforces on every run:

- The three service accounts are system users: nologin shell, locked, no sudo, not in `ctfplayer`'s group.
- There is no answer file; legacy `/root/flag1-3.txt` and `/root/flags.txt` are deleted on re-run.
- A root crontab entry left by the old layout is removed (it would hand the cron exercise root).
- The final self-check asserts each flag's owner/mode, that each account (including `ctfplayer`)
  reads exactly the flags it owns, and that no extra root-owned SUID tool, root cron/sudo grant
  or answer file exists. Any failure makes setup exit non-zero.

Consciously accepted: the three Easy/Medium misconfigurations are all reachable by `ctfplayer` from
the start, and exercise 4 (the root path) can read every flag. That is the point of the Hard tier.
