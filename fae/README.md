# FAE Practice Labs

Four environments for practising hands-on Linux, networking, and troubleshooting, the skills a Field Application Engineer gets paid for. Labs 1, 2 and 4 are deliberately broken and hand you a **field ticket** describing a user complaint, not a fault description. Working out *what* is broken is the exercise. Lab 3 is a build exercise.

> **This README is spoiler-free on purpose.** It holds access, rules and the lab table only. Hints live in [SOLUTIONS.md](SOLUTIONS.md) as a four-rung ladder per fault (method nudge, evidence source, component, reveal). Open it one rung at a time, and only when you are stuck. Each lab teaches once.

---

## The labs

Difficulty is 1-5, scored on four things: number of layers, variety of tools needed, red herrings, and persistence traps. Time-box is the budget for a real attempt; when it runs out, park the lab (state persists) or take the next hint rung.

| Lab | Containers | Objective (job skill) | Difficulty | Time-box | Faults |
|---|---|---|---|---|---|
| **1 - Broken Router** | CT 201 `lab-router-a`, CT 202 `lab-router-b` | Restore connectivity between two hosts on an isolated segment (layered network triage) | 4/5 | 60 min | 3 |
| **2 - Tunnel Failure** | CT 203 `lab-vpn-a`, CT 204 `lab-vpn-b` | Make a site-to-site VPN usable end to end (data-plane triage) | 3/5 | 60 min | 3 |
| **3 - Raw Log Playground** | CT 205 `lab-logs` | Build a log parser that finds incidents in messy data (log forensics) | 2/5 | 90 min | none, build exercise |
| **4 - Name Resolution** | CT 206 `lab-dns-a`, CT 207 `lab-dns-b` | Restore name service for a plant segment (DNS and DHCP triage) | 3/5 | 60 min | 3 |

Labs 1, 2 and 4 have three layered faults each. Fixing one reveals the next, and each is found with a different tool. Real outages are rarely one thing; the instinct to stop at the first thing you find is exactly what this trains out of you.

Each ticket carries the same objective, difficulty and time-box in its header.

---

## Getting in

### Network path

Every container is **dual-homed**:

- **`eth0` - management.** `192.168.10.201-207` on `vmbr0`. This is how you get in. **No fault ever touches it.**
- **`eth1` - the lab segment.** On an isolated bridge (`vmbr1`/`vmbr2`/`vmbr3`) with no uplink. **All breakage lives here.**

> Lab 4 runs a **DHCP server**. It is confined to the isolated `vmbr3` bridge and scoped to `eth1`; it cannot hand out leases on your real LAN.

The Proxmox host advertises `192.168.10.0/24` as a Tailscale subnet route, so from any tailnet device (including the travel laptop) the lab IPs are directly reachable.

```bash
ssh fae@192.168.10.201     # Lab 1, Container-A
ssh fae@192.168.10.202     # Lab 1, Container-B
ssh fae@192.168.10.203     # Lab 2, Site-A gateway
ssh fae@192.168.10.204     # Lab 2, Site-B gateway
ssh fae@192.168.10.205     # Lab 3, log playground
ssh fae@192.168.10.206     # Lab 4, server
ssh fae@192.168.10.207     # Lab 4, client
```

The field ticket is printed as the MOTD at login and saved at `/root/FIELD_TICKET.txt` (Lab 3 uses `/root/LAB_BRIEF.txt`).

### Credentials

- **User:** `fae` has `sudo` (you need it to fix things).
- **Password:** `faelab123` (fallback).
- **Keys:** `deploy.sh` seeds `fae`'s `authorized_keys` from the Proxmox host's `/root/.ssh/authorized_keys`. After adding a key to the host, run `deploy.sh keys all`.
- **No root password** is set. For a root console: `pct enter <CTID>` on the host.

---

## Managing the labs

Run these **on the Proxmox host** (`ssh root@100.81.116.89`):

```bash
bash /root/fae/deploy.sh status                       # containers, snapshot, mgmt path, per-fault state
bash /root/fae/deploy.sh verify lab1 --expect fixed   # exit 0 only if every fault is gone, live AND after reboot
bash /root/fae/deploy.sh reset lab1                   # roll back to the armed state (lab1|lab2|lab3|lab4|all), then prove it re-armed
bash /root/fae/deploy.sh keys all                     # re-seed SSH keys from the host
bash /root/fae/deploy.sh deploy lab2                  # rebuild/re-arm a lab (snapshots only if every fault verified armed)
bash /root/fae/deploy.sh destroy all                  # tear it all down
```

`status` shows, per fault, whether it is **armed** (still broken) or **fixed**, for the live system and for the next boot. A value such as `fixed/boot:armed` means the fix would not survive a reboot. It is a state report, not a grade; the done-check is `verify --expect fixed` (which also requires the ticket symptom to be gone).

**`reset` is your friend.** It rolls back to a snapshot and then verifies every fault re-armed; if one did not, it exits non-zero and says so. Experiment aggressively.

---

## The one rule

**Never reconfigure `eth0`, its address, or the default route.**

That is your only way in. The tickets say the same in-fiction ("it becomes a truck roll"). Every fault is scoped to `eth1` or the lab subnets. If you find yourself editing anything on `eth0`, you have wandered off the exercise. If you do lock yourself out: `pct enter <CTID>` from the host, or `reset` the lab.

---

## Method

The biggest difference between a junior and a senior on a live call is **method**, not knowledge. Juniors guess and change things. Seniors narrow the fault domain until only one thing can be true.

- **Reproduce first.** Write down exactly what you observe, per tool, before changing anything.
- **Work the layers bottom-up:** link, address, neighbour, route, filter, transport, application. Prove each layer before moving up.
- **Predict, then run.** State what you expect a command to print and what result would disprove your hypothesis.
- **Change one thing at a time** and re-test from the complaining side.
- **Confirm a negative with a second, independent tool.**
- **Check persistence.** A fix that does not survive a reboot is not a fix.
- **Write it up.** Root cause, evidence, exact commands.

Generic commands you will want (nothing here is specific to a lab):

```bash
ip -br link ; ip -br addr ; ip route ; ip route get <dst> ; ip neigh
ss -tulpn ; journalctl -u <unit> -n 50 --no-pager ; systemctl status <unit>
tcpdump -ni <if> ... ; ping -c3 <ip> ; nc -vz <ip> <port>
```

---

## The labs, in brief (no hints)

### Lab 1 - Broken Router
**Ticket NSL-49206.** Two plant-floor controllers on an isolated `10.10.10.0/24` segment stopped answering each other overnight. Management access is fine.
`Container-A 10.10.10.10` (CT 201), `Container-B 10.10.10.20` (CT 202).
**Done when:** the ticket scope is met, both directions work, it survives a reboot of both containers, and you can write up the root cause.

### Lab 2 - Tunnel Failure
**Ticket NSL-49037.** A site-to-site OpenVPN link reports connected; users say it is useless.
`Site-A gateway 10.20.20.10` tunnel `10.99.99.1`, LAN `172.16.10.0/24` (CT 203, server); `Site-B gateway 10.20.20.20` tunnel `10.99.99.2`, LAN `172.16.20.0/24` (CT 204, client). Each gateway has a simulated site LAN behind it in a network namespace (`site-a`, `site-b`), so traffic between sites is genuinely forwarded.
**Done when:** the ticket scope is met, reboot included.

### Lab 3 - Raw Log Playground
Not a break/fix. Write a Python parser (standard library only) over `/var/log/syslog`, the rotated `/var/log/syslog.1.gz` and `/var/log/auth.log`. Identify and classify the error categories, report when they happened (not just totals), correlate against `auth.log`, and survive malformed lines without crashing.
**Done when:** your script reports each error class with counts and time windows, names the correlated windows across both files, and processes every line without an unhandled exception. Check your numbers against the answer key in SOLUTIONS.md only once you have your own.

### Lab 4 - Name Resolution
**Ticket NSL-51907.** The operator terminal cannot reach the plant controller by name. IT insists the network is fine.
`lab-dns-a 10.40.40.10` DNS + DHCP server (CT 206); `lab-dns-b` DHCP client (CT 207). Zone: `plant.northstar.example`.
**Done when:** the ticket scope is met, reboot included.

---

## If a lab itself misbehaves

```bash
bash /root/fae/deploy.sh status          # mgmt column + per-fault state
bash /root/fae/deploy.sh verify lab1     # read-only per-fault report (add --expect armed to check it is ready to hand out)
bash /root/fae/deploy.sh reset lab1      # clean armed state, verified
bash /root/fae/deploy.sh deploy lab1     # re-arm from scratch if reset is not enough
pct enter 201                            # root console, bypasses SSH
```

Locked yourself out of a container? That is what `pct enter` and `reset` are for. It is a lab; breaking it is free.
