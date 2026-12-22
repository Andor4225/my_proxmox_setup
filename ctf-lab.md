# CTF Lab

> **Redeployed 2026-07-28 on CTIDs 211–215.** This lab was decommissioned on 2026-07-04 (its original CTIDs 201–205 were handed to the FAE practice labs) and rebuilt on 2026-07-28 on a new, non-conflicting range. Both labs now coexist.

5 Debian 12 LXC containers running a 13-flag CTF challenge set. Total: 2600 points (Easy=100, Medium=200, Hard=300).

> **For LXC setup script work, also read `lxc-gotchas.md`** — 10 known traps from this lab's first build.

## Containers

Static IPs configured via Proxmox `net0` (`gw=192.168.10.1`). These were **DHCP** before the 2026-07-28 rebuild, which contradicted the documented addresses and made the Kali firewall whitelist unreliable.

| CTID | Name | IP | Purpose | Technique | Access |
|------|------|----|---------|-----------|--------|
| 211 | ctf-web-exploit | 192.168.10.211 | SQLi, XSS, SSRF (3 flags) | OWASP A03:2021, A03:2021 / T1539, A10:2021 | Browser: http://IP |
| 212 | ctf-linux-privesc | 192.168.10.212 | SUID, cron, sudo, passwd (4 flags, per-flag isolation) | T1574.007, T1053.003, T1548.003, T1136.001 | `ssh ctfplayer@IP` / `ctfplayer123` |
| 213 | ctf-crypto-forensics | 192.168.10.213 | Base64, stego, XOR log analysis (3 flags) | T1140, T1027.003, T1041 / T1027 | `ssh analyst@IP` / `analyst2024` |
| 214 | ctf-network-recon | 192.168.10.214 | FTP anon, hidden service, port knocking (3 flags) | T1078, T1552.001, T1205.001 | Scan from Kali — no creds |
| 215 | ctf-scoreboard | 192.168.10.215 | Flag submission & progress tracking | n/a | Browser: http://IP |

### CTID range — do not move back to 201–205

CTIDs **201–207** are the FAE practice labs and are actively in use. **300** is the production dfwagentops.com web server; **100/900/901** are a VM and two OpenClaw templates. `deploy.sh` hard-refuses to touch any of them: it whitelists only the five CTIDs derived from its own `CONTAINERS` map, and carries an explicit deny list on top.

## Containers are unprivileged

Since the 2026-07-28 rebuild these run `--unprivileged 1` with **no** `nesting` feature (previously privileged + `nesting=1`).

These containers are deliberately vulnerable *and* reachable from the Kali VLAN. Solving a privesc challenge is supposed to yield root **in the container** — under a privileged LXC that same root is effectively root on the PVE host, which also runs production CT 300 and the backup shares. No challenge setup script uses docker, mount, or modprobe, so nothing needed the privilege.

If a future challenge genuinely requires nesting, re-add it for that one CTID only and keep it unprivileged.

## Flag isolation

Each flag is readable only through its intended path. No box has a root-reads-everything shortcut and no answer file lives on a player-reachable box.

- **CT 212:** flags 4-6 each sit in mode 0400 under `/var/lib/<account>/`, owned by their own nologin service account (`statsvc`, `bkpsvc`, `appsvc`); that exercise's misconfiguration runs as that account, so it yields only that flag. Flag 7 is root-only and only the writable `/etc/passwd` path reaches root. The player account reads none of them, and the old setup answer file is removed on every run.
- **CT 211:** the internal service on `127.0.0.1:9999` runs as its own user and its flag file is not readable by the web app; the URL preview accepts only http/https, so reaching the service (not reading local files) is the SSRF.
- **CT 215:** the scoreboard holds the registered flag text; `/reset` needs loopback plus an admin token, `/submit` is rate-limited.
- **Setup rule:** every `setup.sh` rewrites flag owner/mode each run, so a re-arm never loosens isolation.

## Release gate

A deploy or re-arm is released only after (1) read-only state checks run on pve through `pct exec` (flag owner and mode, who can read what, service users, scoreboard endpoints, fetcher scheme refusals, capture counts, flag hashes never values) and (2) a human playtest recorded in [`ctf/PLAYTEST.md`](ctf/PLAYTEST.md). Per-flag solve scripts are not used (decision 2026-12-01; model safeguards block writing them). Procedure: the `ctf-lab-coach` skill.

## Management

Deploy scripts on both machines:
- **Proxmox host**: `/root/ctf/deploy.sh`
- **Local**: `ctf/deploy.sh` (in this repo)

Commands (run on Proxmox host):
```bash
bash /root/ctf/deploy.sh status            # Show all containers
bash /root/ctf/deploy.sh deploy all        # Deploy everything fresh
bash /root/ctf/deploy.sh reset web         # Wipe & redeploy one challenge
bash /root/ctf/deploy.sh destroy all       # Tear down everything
```

Notes on the deployer (hardened 2026-07-28):
- **`destroy` and `reset` require an explicit target.** There is no `all` default for destructive verbs — a forgotten argument used to mean "destroy everything."
- **Non-interactive safe.** Over `ssh root@host bash /root/ctf/deploy.sh ...` there is no TTY, so confirmation prompts default to **NO** rather than hanging or silently proceeding. Set `CTF_ASSUME_YES=1` to pre-authorise.
- **Batch-tolerant.** One failing challenge no longer aborts the remaining containers. Exit codes: `0` all OK, `1` usage/guard error, `2` one or more targets failed or were skipped.
- **Run it as a file**, never `bash -s < deploy.sh` — piping sets `$0` to `bash` and every challenge setup script fails to resolve.

## Changes 2026-11-28

- **CT 212 isolation:** each flag now sits behind its own account (`statsvc`, `bkpsvc`, `appsvc`, root) with mode 0400 under `/var/lib/<account>/`; the SUID, cron and sudo paths make you that service account, not root, and only the writable `/etc/passwd` path reaches root. The setup answer file was removed.
- **CT 211 fetcher allowlist:** `/preview` accepts only http/https (no `file://`); the internal service on `127.0.0.1:9999` runs as its own user and its flag file is not readable by the web app. The SSRF is reaching that service, not reading local files. Known accepted overlap: the SQLi admin bypass also hands out the XSS cookie.
- **Scoreboard (CT 215):** `/reset` needs a loopback request plus an admin token (stored on CT 215, never in the repo); `/submit` is rate-limited to 10 per minute per client IP.
- **Root password:** the shared container root password is stored root-only on pve (see Known Issues).
- `ctf/SOLUTIONS.md` now carries a four-rung hint ladder (10/20/35/60 percent), the evidence per step, a real-world fix and a technique id for every flag.

## Playtest notes

- Stego (CT 213, flag 9) may be Easy rather than Medium under the rubric; tier unchanged pending Gavin's decision.
- CT 213's hint files are free by design (no point cost).

## Known Issues
- Container root password for all CTF containers: stored root-only in /root/ctf/.root-password on pve

## Network access

- **Primary path — Kali (VirtualBox) over Tailscale**: the attack machine is a travelling Kali VM joined to the tailnet. It reaches the CTF containers at their LAN IPs through the subnet route the Proxmox host (`100.81.116.89`) advertises. **No firewall change needed; confirmed working 2026-07-28.**
- **From the lab LAN** (VLAN 10, `192.168.10.0/24`): direct access to all CTF IPs.
- **Optional — a Kali physically on VLAN 70** (`192.168.77.0/24`): would reach the lab only via the UniFi Dream Machine firewall whitelist, which covers `192.168.10.201-205` and would need widening to `.211-.215`. This is **not** the access path in use (Tailscale is), so it's optional, not blocking. It also covers Proxmox host `.147` and web server `.220`; do not broaden it to all VLAN70→VLAN10 traffic.
