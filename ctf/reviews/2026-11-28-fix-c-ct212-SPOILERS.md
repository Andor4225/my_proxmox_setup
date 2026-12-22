# CT 212 linux-privesc: intended paths and shortcut analysis (SPOILERS; flags masked)

Player starts as `ctfplayer`. Flag files: 1 `/var/lib/statsvc/flag1.txt` (statsvc 0400), 2 `/var/lib/bkpsvc/flag2.txt` (bkpsvc 0400), 3 `/var/lib/appsvc/flag3.txt` (appsvc 0400), 4 `/root/flag4.txt` (root 0400). No answer file.

## Intended paths
1. Easy, SUID PATH hijack (T1574.007 / T1548.001): `/usr/local/bin/statuscheck` is SUID **statsvc**. `find / -perm -4000`, `strings`/`ltrace` shows `cat` via relative path, put a fake `cat` first in PATH, run it -> euid statsvc -> read flag1. (Binary does setreuid(e,e) so sh keeps the identity.) Does NOT give root.
2. Medium, cron + writable script (T1053.003): `/etc/crontab` runs `/opt/scripts/backup.sh` as **bkpsvc** every 2 min; the script is 0777. Append a payload copying flag2 to /tmp, wait up to 2 min. Does NOT give root (root crontab entry is removed on every run).
3. Medium, sudo vim (T1548.003): `sudo -l` shows `(appsvc) NOPASSWD: vim /var/log/app.log`; must use `sudo -u appsvc`; `:!` shell or `:r` reads flag3. Not root.
4. Hard, writable account database (T1098 / T1136.001): `/etc/passwd` is 664 group ctfplayer; add a uid-0 entry with a known hash, su to it, read flag4. Root, so also reads 1-3 (intended).

## Shortcut checklist per exercise
| Check | Ex1 | Ex2 | Ex3 | Ex4 |
|---|---|---|---|---|
| Flag world/group readable, in web/tmp/history/backup | closed (0400 owner only; dir 755 lists name only) | closed; the cron tarball covers /var/log only, flags are in /var/lib | closed | closed (/root 700) |
| Service/misconfig runs as root | closed (statsvc) | closed (bkpsvc; stale root crontab stripped) | closed (appsvc) | accepted: this IS the root path |
| Later flag in earlier exercise's reach | closed: statsvc reads only flag1 | closed | closed | accepted: root reads all |
| Debug/verbose leaks | none | none | none | none |
| Setup script / answer file readable | /root/setup.sh is root-only in /root 700; flags.txt deleted | same | same | same |
| Re-run changes location/mode | fixed owner/mode every run, legacy files removed | stale root cron removed | sudoers rewritten | n/a |
| One-liner tool trivialises it | linpeas finds SUID; PATH hijack still manual | linpeas/pspy finds job; still need payload | GTFOBins vim; needs `-u appsvc` | linpeas flags writable passwd; hash forging manual |

Cross-exercise chains reviewed:
- Ex1/2/3 identity -> /etc/passwd: gaining statsvc/bkpsvc/appsvc grants nothing; the passwd write access comes from ctfplayer's group, which the player already had, and exercise 4 is its own flag. Service accounts are not in ctfplayer's group (self-check asserts it).
- Ex1/3 identity -> backup.sh (0777) -> flag2: reachable, but `ctfplayer` has the same access from the start, so no new grant. Consciously accepted (it is the Ex2 misconfiguration itself).
- Any service identity -> sudo: only `ctfplayer` has a sudoers rule; asserted by the self-check (`sudo -l -U ctfplayer` shows only `(appsvc)`).
- Ex3 vim as appsvc can write app.log and appsvc's dir only; cannot touch other flags (0400 other owners).
- Free flag from reading other files: no flag value exists anywhere else in setup output; self-check counts exactly 4 flag files.
- Residual: the fact all four exercises are open from the first login means exercise order is free; each is independent, which is the goal.
