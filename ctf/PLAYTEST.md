# CTF Playtest Checklist

Spoiler-free: no methods, no flag values. Work through it on the deployed lab after the read-only state checks pass (see the `ctf-lab-coach` skill, "Release gate"). One row per flag; fill the table in a copy or in place and date it. Flags are numbered 1-13 in scoreboard order: CT 211 = 1-3, CT 212 = 4-7, CT 213 = 8-10, CT 214 = 11-13.

Run: date ______  Tester ______  Lab build / re-arm date ______  Attack box ______

Columns: **Captured** y/n. **Intended path** y/n (did the solve follow the designed route; if n, describe the shortcut in Notes). **Time** to capture (minutes). **Hints** used (H1-H4 count, flag reveal = revealed). **Notes**: stuck points, unclear evidence, anything broken.

| # | CT | Label | Captured (y/n) | Intended path (y/n) | Time (min) | Hints used | Notes |
|---|----|-------|----------------|---------------------|-----------|------------|-------|
| 1 | 211 | SQL injection | | | | | |
| 2 | 211 | Stored XSS / session theft | | | | | |
| 3 | 211 | SSRF (URL preview) | | | | | |
| 4 | 212 | SUID binary | | | | | |
| 5 | 212 | Cron job | | | | | |
| 6 | 212 | Sudo misconfiguration | | | | | |
| 7 | 212 | Writable passwd file | | | | | |
| 8 | 213 | Encoded message (base64 chain) | | | | | |
| 9 | 213 | Image steganography | | | | | |
| 10 | 213 | Log analysis (XOR exfiltration) | | | | | |
| 11 | 214 | Anonymous FTP | | | | | |
| 12 | 214 | Non-standard port service | | | | | |
| 13 | 214 | Port knocking | | | | | |

Totals: captured ___ / 13. Points ___ / 2600.

## Per-flag questions (answer for any flag marked n or stuck)

- Did you reach a flag without the intended step (a shortcut)? Where, and what did you see first?
- Did any one flag give you another flag's material (shared account, file, credential)?
- Was each step deducible from evidence the previous step gave you, or did you guess?
- Does the tier (Easy/Medium/Hard) match your time and hints?

## Lab-wide items

| Item | Result (y/n) | Notes |
|------|--------------|-------|
| State checks passed before the playtest (date) | | |
| All 5 hosts reachable at their documented IPs | | |
| Scoreboard shows 13 flags and a 2600 point total | | |
| Each captured flag is accepted by the scoreboard once; a repeat submit is not double counted | | |
| Wrong submissions are rejected cleanly (no stack trace) | | |
| Reset of one box (`deploy.sh reset <target>`) re-arms it, and its flag is still accepted | | |
| Player account could not read another flag's file by direct access | | |
| No flag value found in any web page, banner, history or readable file outside its intended path | | |
| Wrong credentials / dead ends in decoy files behave as designed | | |

## Sign-off

Shortcuts found and fixed or accepted: ______
Tier changes proposed (Gavin decides): ______
Released (y/n, date): ______
