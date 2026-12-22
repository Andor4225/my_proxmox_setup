# SOLUTIONS — spoilers ahead

> ## STOP
>
> This file contains the complete answers. Each lab teaches you exactly once; reading it first spends that for nothing.
>
> If you are stuck, use the **hint ladder** under each lab below, **one rung at a time**, and stop as soon as you are unstuck. The ladder per fault is: (1) a method nudge, (2) an evidence source, (3) which component, (4) the reveal step. Everything below the ladder in a lab section is the full answer.
> Come back to the full sections only to check your work or to read the *why* after you have solved it.

---

# Lab 1 — The Broken Router (v2)

> Ticket **NSL-49206**. This is the *second* fault set for lab 1. The original three faults
> (`/28` netmask, bogus next-hop, poisoned ARP) are preserved as **Appendix A** at the bottom
> of this file, and can be re-armed with `break-v1.sh` if you want to redo them.

## The three faults

| # | Where | Fault | Found with |
|---|---|---|---|
| 1 | CT 202 (B) | nftables rule dropping **ICMP echo-request only** on eth1 — TCP untouched | `nft list ruleset` |
| 2 | CT 202 (B) | Strict `rp_filter` + an nft-set **fwmark** steering A's source into policy table 100 (`10.10.10.10 dev lo`) | `dmesg` martians + `sysctl` |
| 3 | CT 201 (A) | `tc` netem qdisc discarding **100% of egress** on eth1 | `tc qdisc show` |

Deliberately, **none** of `ip addr` / `ip route` / `ip neigh` finds any of these - those were v1's tools.

**Persistence (intended design, not a defect).** A reboot must not repair the lab, and PVE rewrites `/etc/network/interfaces` on every container start, so a config-file source for the qdisc / policy rule is not durable on this platform. Each box therefore carries one boot-time systemd oneshot, deliberately given a plausible name: `plant-segment-profile.service` running `/usr/local/sbin/plant-segment-profile.sh` (on CT 201 it re-applies fault 3; on CT 202 faults 1 and 2). The sysctl drop-ins are separate, realistic config. A learner finds the unit the way a real engineer would: "what brings it back at boot?" -> list enabled units that are not part of Debian. Disable it (or remove it) to make the fix hold. verify.sh treats "unit enabled and script present" as the boot re-arm path.

## Hint ladder (use one rung at a time)

**Fault 3 (CT 201, egress qdisc)**
1. Method: "In both directions nothing arrives. Which box transmits nothing at all, and how do you know - with what evidence, from which side?"
2. Evidence source: "Something that shows what is on the wire at A while you ping, and something that shows how the interface queues outbound packets."
3. Component: "Host A, interface eth1, the traffic-control layer (below the capture point)."
4. Reveal step: `tc qdisc show dev eth1` shows a netem qdisc with loss 100%; `tc qdisc del dev eth1 root`.

**Fault 2 (CT 202, reverse-path filter + policy lookup)**
1. Method: "B can now reach A but A cannot reach B. Do A's packets arrive at B? What do you see where they arrive, and what do you not see?"
2. Evidence source: "The kernel's own record of packets it refused, and a per-protocol drop counter. Prefer the counter if the log is noisy (the log is rate limited and, in a container, is the shared host ring buffer)."
3. Component: "Host B, ingress validation of the source address (reverse-path check) and the policy routing it consults."
4. Reveal step: `dmesg -T | grep -i martian`; `nstat -az | grep -i ReversePath`; `ip rule show`, `ip route show table 100`, `nft list ruleset`; then the fix list under Fault 2.

**Fault 1 (CT 202, protocol filter)**
1. Method: "Is every kind of traffic to B failing, or only some? Prove it with two independent tests before you believe either."
2. Evidence source: "A listing of the packet-filter rules on B, read in order."
3. Component: "Host B, input filtering for traffic arriving on eth1."
4. Reveal step: `nft list ruleset` shows the echo-request drop; `nft delete table inet plant_filter`.

**Boot persistence (both boxes)**
1. Method: "The reporter rebooted and it came back. What on the box runs at boot that you did not write?"
2. Evidence source: "The list of enabled units that are not part of the distribution, and the files they run."
3. Component: "One oneshot unit per box, in /etc/systemd/system, running a script from /usr/local/sbin."
4. Reveal step: `systemctl disable --now plant-segment-profile.service` and remove the script, on both boxes.

> Evidence note for fault 2: `nstat -az IPReversePathFilter` is the expected counter, to be confirmed on first deploy (see the repo notes); the dmesg path remains valid.

## Discovery order (each fix reveals the next)

**Stage 1 — nothing works in either direction.** A transmits nothing at all (fault 3), so both directions look dead.
**Stage 2 — after clearing fault 3**, B→A ping works but A→B still fails. A's packets now arrive at B and are dropped at the *routing decision* (fault 2), logging `martian source` in B's ring buffer.
**Stage 3 — after fixing fault 2**, `nc -vz 10.10.10.20 22` from A **succeeds** while `ping` still fails. That is the payoff: ICMP is filtered, TCP is not (fault 1).

## Fault 3 — the invisible qdisc

**What's wrong.** `tc qdisc ... root netem loss 100%` on A's eth1. Every address, route, and neighbour entry reads perfectly; packets are discarded on enqueue — *upstream of the AF_PACKET tap*, so `tcpdump` on A does not even show A's own outbound packets. That detail is the tell: if your own capture can't see your own transmissions, the loss is below the capture point.

**Detect / fix (CT 201):**
```bash
tc qdisc show dev eth1          # 'qdisc netem ... loss 100%'
tc -s qdisc show dev eth1       # dropped counter climbing
tc qdisc del dev eth1 root
```

## Fault 2 — strict reverse-path filtering

**What's wrong.** `rp_filter=1` (strict) on `all` and `eth1`. An nft `prerouting` rule marks packets from `10.10.10.10` with `0x64`; an `ip rule` keys on that **fwmark** and sends the lookup to table 100, which says `10.10.10.10 dev lo`. The reverse-path lookup therefore resolves to `lo`, not `eth1`, so the kernel drops the packet as a martian *before* any firewall or socket sees it.

**Why fwmark and not `iif`:** strict RPF calls `__fib_validate_source()`, which builds its own flow with `oif = 0` — so `flowi4_iif` is `LOOPBACK_IFINDEX`, and an `iif`-keyed rule **can never match**. It does honour `skb->mark` when `src_valid_mark=1`. (The first build of this lab used `iif` and the fault was completely inert while every config check passed — caught only by testing for the martian log.)

**Detect:**
```bash
dmesg -T | grep -i martian            # the smoking gun
sysctl -a | grep -E 'rp_filter|src_valid_mark'
ip rule show                          # pref 100 ... fwmark 0x64 lookup 100
ip route show table 100
nft list ruleset                      # the mark rule in table 'plant_mark'
```
> `ip route get 10.10.10.10 from 10.10.10.20 iif eth1` is **not** a valid test — the explicit `iif` populates `flowi4_iif`, which the real Reverse Path Forwarding (RPF) path never does. It will show the poisoned result even when the fault is inert.

**Fix (CT 202):**
```bash
sysctl -w net.ipv4.conf.all.rp_filter=0
sysctl -w net.ipv4.conf.eth1.rp_filter=0
ip rule del pref 100
ip route flush table 100
nft delete table ip plant_mark                       # (this is the mark rule; the table is named plant_mark)
rm -f /etc/sysctl.d/99-zz-plant-hardening.conf
```
**The non-obvious-file trap:** `/etc/sysctl.d/60-plant-net.conf` looks like the culprit and sets the knobs to `0`, but `99-zz-plant-hardening.conf` sorts later and overrides it, so editing only the obvious file leaves strict RPF in force. Note the honest limit: strict RPF alone breaks nothing; it is the poisoned lookup (mark rule + ip rule + table 100) that drops packets, and that comes back via the boot unit. A complete fix removes the poison, the boot unit, and the strict setting.

## Fault 1 — ICMP filtered, TCP is not

**What's wrong.** nft table `inet plant_filter`, chain `plant_in` (hook input). Rules 1–2 unconditionally accept `iifname eth0` and `ip saddr 192.168.10.0/24` — that is what keeps your SSH alive. Rule 3 drops `icmp type echo-request` arriving on eth1 from the lab subnet. TCP is never touched, which is why the night-shift file copy in the ticket succeeded.

**Detect:**
```bash
ping 10.10.10.20                # fails
nc -vz 10.10.10.20 22           # SUCCEEDS  <-- the whole lesson
nft list ruleset
nft list ruleset | grep -A5 counter    # drop counter climbing
```

**Fix (CT 202):**
```bash
nft delete table inet plant_filter
```

## Verify
```bash
ping -c3 10.10.10.20    # from A
ping -c3 10.10.10.10    # from B
# then reboot BOTH and repeat - the boot unit must be gone:
systemctl disable --now plant-segment-profile.service
rm -f /usr/local/sbin/plant-segment-profile.sh
```
On the host: `bash /root/fae/deploy.sh verify lab1 --expect fixed` must exit 0 (live, boot and symptom).

## Root cause, written up
> Three independent faults on the `10.10.10.0/24` plant segment, none of them visible in addressing, routing, or neighbour state. CT 201 carried a netem qdisc discarding 100% of egress on `eth1`. CT 202 had strict reverse-path filtering enabled, combined with a firewall mark steering the peer's source address into a policy routing table that resolved it to `lo`, causing ingress packets to be dropped as martians at the routing decision. CT 202 additionally filtered ICMP echo-request on the lab interface while leaving TCP unaffected, which is why file transfers succeeded while ping did not. Management interfaces were not involved at any point.

## Why this set teaches something v1 did not
v1 was three *configuration* faults, all visible in `ip` output. v2 is three faults that are all invisible to `ip` — they live in the qdisc layer, the routing-decision layer, and the filter layer. The habit it builds: when addressing and routing read perfectly and traffic still dies, you are looking at the wrong layer, not the wrong value.

---

# Lab 2 — The Tunnel Failure

## The three faults

| # | Where | Fault | Found with |
|---|---|---|---|
| 1 | CT 203 (A, server) | `net.ipv4.ip_forward = 0` | `sysctl` |
| 2 | CT 204 (B, client) | Route to the far site LAN deleted | `ip route` |
| 3 | Both | MTU black-hole: `tun-mtu 1500`, `mssfix 0`, `mtu-disc yes`, carrier MTU 1400 on B | `ip link`, `ping -M do -s` |

The tunnel stays `active (running)` throughout. That's the trap: the control plane is healthy and says nothing about the data plane.

## Hint ladder (use one rung at a time)

**Fault 3 (both gateways, MTU / MSS / DF)**
1. Method: "The ticket says small things work and big things hang. Reproduce that between the gateways with a test that cannot hide behind fragmentation."
2. Evidence source: "A ping with a chosen size and the Don't-Fragment bit set, interface MTUs on both ends, and the tunnel daemon's sizing options in its config file."
3. Component: "The carrier interface on the client gateway and the sizing directives in both OpenVPN configs."
4. Reveal step: `ping -M do -s 1400 10.99.99.1` fails, `-s 100` passes; fix per Fault 3 below.

**Fault 1 (CT 203, forwarding)**
1. Method: "Gateway-to-gateway works. Does that prove a host behind one gateway can reach a host behind the other? What is different about the gateway as a destination versus as a router?"
2. Evidence source: "Test from inside the site LAN (the namespace), and read the kernel's forwarding setting and where it is configured at boot."
3. Component: "Site-A gateway, kernel forwarding, the sysctl drop-in files."
4. Reveal step: `sysctl net.ipv4.ip_forward` is 0; remove `/etc/sysctl.d/99-zz-lab-tuning.conf` and `sysctl -w`.

**Fault 2 (CT 204, route)**
1. Method: "After forwarding works, the request leaves Site B but nothing returns. Which gateway must know how to reach which LAN?"
2. Evidence source: "The routing table on each gateway and the kernel's routing decision for an address in the far LAN."
3. Component: "Site-B gateway, the route for the Site-A LAN, and the OpenVPN client config that is supposed to supply it."
4. Reveal step: `ip route get 172.16.10.100`; add the route, and un-comment the `route` line in `/etc/openvpn/client.conf`.

## Fault 3 first — the MTU black-hole

Take this one first; it's the one the ticket actually describes.

**What's wrong.** `setup.sh` builds a sane relationship: carrier (`eth1`) MTU **1500**, `tun-mtu` **1300**, `mssfix 1250` — the encapsulated packet fits inside the carrier with headroom. `break.sh` inverts it:

- `tun-mtu 1500` — the tunnel now claims a full-size MTU
- carrier `eth1` MTU **1400** on B — but the underlying link can no longer carry it
- `mssfix 0` — disables TCP MSS clamping, so TCP stops negotiating around it
- `mtu-disc yes` — sets DF on the outer datagram, so the kernel **drops** oversized packets instead of fragmenting

That last one is what makes it a true black-hole rather than "a bit slow." Small packets fit and sail through; large ones are silently discarded with no ICMP getting back. Hence: ping fine, `scp` hangs forever.

**Detect:**
```bash
ping -c3 -s 100  -M do 10.99.99.1       # passes
ping -c3 -s 1400 -M do 10.99.99.1       # fails  <-- the whole diagnosis
ip link show eth1                        # mtu 1400 on B, 1500 on A — mismatch
grep -E 'tun-mtu|mssfix|mtu-disc' /etc/openvpn/*.conf
tracepath 10.99.99.1
```

**Fix (both containers):**
```bash
# restore the carrier MTU on B (CT 204)
ip link set eth1 mtu 1500
echo 1500 > /etc/lab-vpn/eth1.mtu        # persisted value read by lab-netprep

# fix the OpenVPN config on BOTH
sed -i 's/^tun-mtu .*/tun-mtu 1300/'   /etc/openvpn/*.conf
sed -i 's/^mssfix .*/mssfix 1250/'     /etc/openvpn/*.conf
sed -i '/^mtu-disc /d'                 /etc/openvpn/*.conf

systemctl restart openvpn@server         # on A
systemctl restart openvpn@client         # on B
```

## Fault 1 — forwarding disabled

**What's wrong.** CT 203 has `net.ipv4.ip_forward = 0`, persisted in `/etc/sysctl.d/99-zz-lab-tuning.conf`. Traffic from a site host reaches the gateway and is dropped rather than passed between `tun0` and the LAN side.

The filename is deliberate: it sorts **after** `99-lab-vpn.conf`, so the fault wins on boot. Fixing the wrong file leaves it broken after a reboot — a genuinely realistic trap.

**Detect:**
```bash
sysctl net.ipv4.ip_forward               # 0
cat /proc/sys/net/ipv4/ip_forward
grep -rn ip_forward /etc/sysctl.d/ /etc/sysctl.conf
```

**Fix (CT 203):**
```bash
rm -f /etc/sysctl.d/99-zz-lab-tuning.conf
sysctl -w net.ipv4.ip_forward=1
sysctl --system | grep ip_forward
```
Endpoint-to-endpoint ping works even with forwarding off — the gateway is the *destination* there, not a router. Only LAN-to-LAN traffic exposes it. Test at the right layer.

## Fault 2 — the missing return route

**What's wrong.** CT 204's route to Site-A's LAN (`172.16.10.0/24`) over the tunnel was deleted. Traffic reaches Site-A and Site-A can reply, but B has no path back — classic one-way, and easy to misread as a Site-A problem.

**Detect:**
```bash
ip route                                 # on B — no 172.16.10.0/24
ip route get 172.16.10.100
```

**Fix (CT 204):**
```bash
ip route add 172.16.10.0/24 via 10.99.99.1 dev tun0
```
For persistence add a matching `route` directive to `/etc/openvpn/client.conf` (the config already carries the working-state pattern from `setup.sh`).

## Verify
```bash
# tunnel endpoints
ping -c3 10.99.99.1

# LAN to LAN — the real test
ip netns exec site-a ping -c3 172.16.20.100

# large payload, DF set — proves the MTU fix
ip netns exec site-a ping -c3 -M do -s 1272 172.16.20.100    # tun0 MTU 1300 minus 28

# then reboot BOTH and repeat
```
On the host: `bash /root/fae/deploy.sh verify lab2 --expect fixed` must exit 0.

## Root cause, written up
> Three faults across both gateways. The OpenVPN tunnel remained established throughout, masking a broken data plane. (1) `net.ipv4.ip_forward` was 0 on the Site-A gateway, preventing routing between the tunnel and the site LAN. (2) The Site-B gateway was missing its route to `172.16.10.0/24`, eliminating the return path. (3) The tunnel MTU was raised to 1500 while the Site-B carrier interface was reduced to 1400, with MSS clamping disabled and path-MTU discovery forcing DF — creating a black-hole in which small packets passed and full-size payloads were silently dropped, producing hung transfers with no error. Management interfaces were not involved.

---

# Lab 3 — The Raw Log Playground

No faults — this is a build exercise. Below is one correct approach, not the only one.

## What's in the data

- **4 error classes**, injected in **12 time-clustered bursts**: NIC link flaps (`eth1`), TCP retransmission/SYN-flood style events, USB peripheral disconnects, OOM-killer + disk I/O errors.
- **~35% error density inside a burst** — they're findable but not obvious.
- **`auth.log` failure bursts are pinned to the NIC-flap windows.** That's the correlation.
- **~16 malformed lines** across 8 types: garbage timestamps, truncation, missing process field, missing pid brackets, control characters, empty lines.
- **`syslog.1.gz`** holds ~4,500 genuinely older lines (base date precedes the live file).

## The traps

1. **Space-padded day.** `Jul  4 09:00:00` has *two* spaces. `line.split(' ')` yields an empty field and shifts everything. Use `split(None, N)` (splits on runs of whitespace) or a regex.
2. **No year in syslog timestamps.** You must supply one, and handle a year rollover if the range crosses December.
3. **Sorting timestamps as text is wrong.** `"Jul"` < `"Jun"` lexicographically. Convert to a comparable value.
4. **Encoding.** Control characters mean `open(..., errors="replace")` or reading bytes; a plain read can raise.
5. **Rotation ordering.** `.gz` is *older*. Prepend it.

## Hint ladder (parser method; use one rung at a time)

**Reading the files**
1. Method: "Print the first 3 lines and look at them with a hex-aware eye. What assumptions does your first parse make about whitespace?"
2. Evidence source: "`awk` on a handful of lines, `cat -A` on the odd ones, `python3 -c` on one line."
3. Component: "The day-of-month field, and the bytes in a few lines."
4. Reveal: the day is space-padded (`Jul  4`), so split on runs of whitespace or use a regex; read with `errors="replace"`.

**Time handling**
1. Method: "What is the smallest thing you can bucket by that turns a pile of lines into episodes?"
2. Evidence source: "A histogram per hour, per class."
3. Component: "Convert (month, day, h, m, s) to a comparable number; do not sort text; the year is absent."
4. Reveal: bucket by hour (or cluster events with gaps over 15 minutes), months compare numerically.

**Rotation and correlation**
1. Method: "Which file holds the older data, and what happens to your counts if you forget it?"
2. Evidence source: "`zcat` the rotated file and compare the first and last timestamps with the live file."
3. Component: "The `.gz` is older: read it first. Correlate on the hours where one class peaks."
4. Reveal: only the link-flap windows in the live file line up with auth failures; see the answer key.

## Answer key (generated from gen-syslog.sh, seed 20260704)

The generator uses a portable PRNG, so these numbers are identical on every machine and every awk. `fae/tests/test-lab3-key.sh` regenerates the data with mawk and gawk and fails if anything below drifts. Class = first match of the reference regexes in the reference parser (below). Episode = events of one class with gaps up to 15 min; episodes under 3 events are stray overlaps with background text and are ignored. Expect your own counts to match the class totals exactly if you classify the same way; small differences in episode boundaries are fine.

```
LINES  syslog=11016 syslog.1.gz=4515 auth.log=2758
MALFORMED (unparseable by the reference regex)  syslog=6 syslog.1.gz=9
CLASS COUNTS (live syslog / rotated / total)
  nic_flap     33 /    40 /    73
  tcp_error    22 /    33 /    55
  usb_drop     23 /    22 /    45
  oom_disk     29 /    34 /    63
EPISODES (gap > 900 s starts a new one; episodes of >= 3 events): class  start - end  events
  nic_flap  Jun 28 00:26:58 - Jun 28 00:36:48    6
  nic_flap  Jun 28 02:00:17 - Jun 28 02:15:36   12
  nic_flap  Jun 28 04:07:09 - Jun 28 04:15:39    8
  nic_flap  Jun 28 06:27:27 - Jun 28 06:41:03   14
  nic_flap  Jul  4 00:43:02 - Jul  4 00:52:36    9
  nic_flap  Jul  4 04:27:31 - Jul  4 04:35:02    8
  nic_flap  Jul  4 10:34:35 - Jul  4 10:46:29    6
  nic_flap  Jul  4 15:58:03 - Jul  4 16:08:43   10
  (nic_flap: 0 stray event(s) in episodes smaller than 3, ignore)
  tcp_error Jun 28 01:20:15 - Jun 28 01:28:02   12
  tcp_error Jun 28 05:01:17 - Jun 28 05:06:21    7
  tcp_error Jun 28 08:13:27 - Jun 28 08:23:53   14
  tcp_error Jul  4 03:10:39 - Jul  4 03:15:44   12
  tcp_error Jul  4 12:22:50 - Jul  4 12:28:17    7
  tcp_error Jul  4 19:45:12 - Jul  4 19:50:01    3
  (tcp_error: 0 stray event(s) in episodes smaller than 3, ignore)
  usb_drop  Jun 28 02:47:02 - Jun 28 02:54:31    8
  usb_drop  Jun 28 05:43:35 - Jun 28 05:49:47   10
  usb_drop  Jun 28 09:08:47 - Jun 28 09:13:36    4
  usb_drop  Jul  4 07:02:28 - Jul  4 07:05:55    8
  usb_drop  Jul  4 14:09:22 - Jul  4 14:19:48   10
  usb_drop  Jul  4 21:48:00 - Jul  4 21:56:05    5
  (usb_drop: 0 stray event(s) in episodes smaller than 3, ignore)
  oom_disk  Jun 28 01:17:56 - Jun 28 01:25:59    5
  oom_disk  Jun 28 03:25:39 - Jun 28 03:38:58   17
  oom_disk  Jun 28 05:00:43 - Jun 28 05:06:35    3
  oom_disk  Jun 28 07:32:11 - Jun 28 07:34:23    6
  oom_disk  Jun 28 08:15:12 - Jun 28 08:18:40    3
  oom_disk  Jul  4 08:51:35 - Jul  4 09:00:50   16
  oom_disk  Jul  4 17:46:25 - Jul  4 17:54:23   10
  (oom_disk: 3 stray event(s) in episodes smaller than 3, ignore)
AUTH FAILURES total=72
CORRELATION: auth failures inside each link-flap episode (+/- 5 min)
  Jun 28 00:26:58 - Jun 28 00:36:48  flaps=  6  auth_failures=  0
  Jun 28 02:00:17 - Jun 28 02:15:36  flaps= 12  auth_failures=  0
  Jun 28 04:07:09 - Jun 28 04:15:39  flaps=  8  auth_failures=  0
  Jun 28 06:27:27 - Jun 28 06:41:03  flaps= 14  auth_failures=  0
  Jul  4 00:43:02 - Jul  4 00:52:36  flaps=  9  auth_failures= 28
  Jul  4 04:27:31 - Jul  4 04:35:02  flaps=  8  auth_failures= 13
  Jul  4 10:34:35 - Jul  4 10:46:29  flaps=  6  auth_failures= 14
  Jul  4 15:58:03 - Jul  4 16:08:43  flaps= 10  auth_failures= 17
```

The malformed counts are lines the reference regex cannot parse (garbage timestamps, truncated, empty). Your parser may legitimately salvage a few more or fewer; report your own number and the categories. The correlation is real only for the four live-file link-flap windows; the four rotated-file windows have no auth.log counterpart (auth.log covers the live span only).

## Reference approach

```python
#!/usr/bin/env python3
"""Parse syslog + auth.log, classify errors, find bursts, correlate."""
import gzip, io, re, sys
from collections import Counter, defaultdict

MONTHS = {m: i for i, m in enumerate(
    "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split(), 1)}

# Space-padded day is why this is a regex and not a split().
LINE = re.compile(
    r'^(?P<mon>[A-Z][a-z]{2})\s+(?P<day>\d{1,2})\s+'
    r'(?P<h>\d{2}):(?P<m>\d{2}):(?P<s>\d{2})\s+'
    r'(?P<host>\S+)\s+(?P<proc>[^:\[]+)(?:\[(?P<pid>\d+)\])?:\s*(?P<msg>.*)$')

CLASSES = {
    "nic_flap":  re.compile(r'NIC Link is (Down|Up)', re.I),
    "tcp_error": re.compile(r'\bTCP\b.*(retransmi|timeout|SYN flooding)|nf_conntrack.*table full', re.I),
    "usb_drop":  re.compile(r'usb .*disconnect', re.I),
    "oom_disk":  re.compile(r'Out of memory|blk_update_request.*I/O error|EXT4-fs error', re.I),
}

def read_lines(path):
    op = gzip.open if path.endswith(".gz") else open
    with op(path, "rt", encoding="utf-8", errors="replace") as fh:
        for n, line in enumerate(fh, 1):
            yield path, n, line.rstrip("\n")

def parse(line):
    m = LINE.match(line)
    if not m:
        return None
    d = m.groupdict()
    mon = MONTHS.get(d["mon"])
    if not mon:
        return None
    # Comparable key. Year is unknown in syslog; a fixed base is fine here
    # because we only ever compare within this dataset.
    key = (mon, int(d["day"]), int(d["h"]), int(d["m"]), int(d["s"]))
    return key, d

def classify(msg):
    for name, rx in CLASSES.items():
        if rx.search(msg):
            return name
    return None

def main():
    counts, malformed, buckets = Counter(), [], defaultdict(Counter)
    # .gz is OLDER — read it first so the timeline is in order.
    for path in ("/var/log/syslog.1.gz", "/var/log/syslog"):
        for src, n, line in read_lines(path):
            if not line.strip():
                malformed.append((src, n, "empty")); continue
            got = parse(line)
            if not got:
                malformed.append((src, n, line[:60])); continue
            key, d = got
            cls = classify(d["msg"])
            if cls:
                counts[cls] += 1
                buckets[(key[0], key[1], key[2])][cls] += 1   # bucket by hour

    print("=== error classes ===")
    for cls, c in counts.most_common():
        print(f"  {cls:10} {c:6}")
    print(f"\nmalformed/unparsed: {len(malformed)}")

    print("\n=== hours with error activity (episodes) ===")
    for hr in sorted(buckets):
        tot = sum(buckets[hr].values())
        if tot:
            print(f"  {hr[0]:02d}-{hr[1]:02d} {hr[2]:02d}:00  total={tot:4}  "
                  + " ".join(f"{k}={v}" for k, v in buckets[hr].items()))

    # --- correlation: NIC-flap hours vs auth failure hours ---
    nic_hours = {hr for hr, c in buckets.items() if c.get("nic_flap")}
    auth_hours = Counter()
    for src, n, line in read_lines("/var/log/auth.log"):
        if "Failed password" in line or "authentication failure" in line:
            got = parse(line)
            if got:
                k = got[0]
                auth_hours[(k[0], k[1], k[2])] += 1

    print("\n=== correlation ===")
    for hr in sorted(set(auth_hours) & nic_hours):
        print(f"  {hr[0]:02d}-{hr[1]:02d} {hr[2]:02d}:00  "
              f"nic_flaps={buckets[hr]['nic_flap']:3}  auth_failures={auth_hours[hr]:3}")

if __name__ == "__main__":
    sys.exit(main())
```

## What "done" looks like

- All four classes identified with counts.
- Errors visibly **clustered** into episodes, not spread evenly.
- The NIC-flap hours and the `auth.log` failure hours **line up** — the correlated windows.
- Malformed lines counted and skipped, never fatal.
- `syslog.1.gz` included, ordered before the live file.

## The lesson

The classification is the easy half. The valuable half is **bucketing by time** — because it converts a pile of strings into *events*, and events are what you escalate, correlate, and write up. `grep -c` gives you a number; a histogram gives you an incident.
---

# Lab 4 — The Name Resolution Failure

> Ticket **NSL-51907**. CT 206 `lab-dns-a` (dnsmasq: DNS + DHCP) and CT 207 `lab-dns-b` (client),
> on the isolated `10.40.40.0/24` segment (vmbr3). Zone: `plant.northstar.example`.

## The three faults

| # | Where | Fault | Found with |
|---|---|---|---|
| 1 | CT 206 | dnsmasq bound to `127.0.0.1` + a DROP on port 53 from eth1 → queries **time out** | `ss -ulnp`, `dig` |
| 2 | CT 207 | Stale `/etc/hosts` entry for `hmi.…` → `getent` and `dig` **disagree** | `getent` vs `dig`, `nsswitch.conf` |
| 3 | CT 206 | Wrong A record for `controller-a` + a 3600s `neg-ttl`/`local-ttl` | `dig` ANSWER + TTL |

## Hint ladder (use one rung at a time)

**Fault 1 (CT 206, resolver not serving the segment)**
1. Method: "A timeout and a refusal mean different things. Which did you get, and what does that say about whether anything is listening and whether the packet arrives?"
2. Evidence source: "What the server's sockets are actually bound to (ask the kernel, not the config), and the host firewall counters."
3. Component: "Server CT 206: the dnsmasq binding config, and the INPUT filter for port 53 on eth1."
4. Reveal step: `ss -ulnp` shows 127.0.0.1 only; fix per Fault 1 below (the original `interface=` line is left commented out in the same file).

**Fault 2 (CT 207, client override)**
1. Method: "Two tools give two different answers for the same name. Which path does each take, and which one does your application use?"
2. Evidence source: "The resolver-order configuration and the static host table on the client."
3. Component: "Client CT 207: name-service switch order and the static hosts file."
4. Reveal step: `getent hosts` vs `dig +short`; delete the `hmi.` line from `/etc/hosts`.

**Fault 3 (CT 206, wrong record and cache)**
1. Method: "Check the answer AND how long it is allowed to live. If you fixed it and it still looks wrong, what did your fix not reach?"
2. Evidence source: "The ANSWER section with its TTL, and every file in the resolver's config directory in sort order."
3. Component: "Server CT 206: the record file and the later file that sets cache lifetimes; also how the daemon re-reads config."
4. Reveal step: fix the record, remove the TTL file, `systemctl restart dnsmasq` (a reload does not re-read its own config).

**Boot persistence (both boxes)**
1. Method: "PVE rewrites the hosts file at every container start, and the reporter rebooted. What puts things back?"
2. Evidence source: "Enabled units that are not part of the distribution, and the script each one runs."
3. Component: "One oneshot per box, running a script from /usr/local/sbin."
4. Reveal step: `systemctl disable --now plant-name-profile.service` and remove the script, on both boxes.

## The core skill: what the *failure mode* tells you

Before touching anything, learn to read the four outcomes — they point at completely different layers:

| `dig` says | Meaning | Look at |
|---|---|---|
| `connection timed out; no servers could be reached` | **Nothing answered.** Server down, not listening, or filtered. | `ss -ulnp`, firewall, routing |
| `status: REFUSED` | Something answered and **said no**. Server is up; ACL/policy rejected you. | dnsmasq ACLs, `interface=` scoping |
| `status: NXDOMAIN` | Server answered authoritatively: **that name does not exist**. | the zone data |
| `status: SERVFAIL` | Server tried and **failed** (broken upstream/DNSSEC). | upstream resolver, forwarders |

Fault 1 is engineered to produce a **timeout, not REFUSED** — that's why there's a DROP rule as well as the localhost bind. With nothing listening, the kernel would return ICMP port-unreachable and `dig` would say *connection refused*, which teaches the wrong lesson.

## Fault 1 — the resolver stopped serving the segment

**Detect (server, CT 206):**
```bash
ss -ulnp | grep dnsmasq        # 127.0.0.1:53 — NOT 10.40.40.10:53
ss -tlnp | grep dnsmasq
iptables -L INPUT -n -v        # DROP on 53 from eth1, counters climbing
grep -rn 'listen-address\|interface=' /etc/dnsmasq.d/
```
**Detect (client, CT 207):** `dig @10.40.40.10 controller-a.plant.northstar.example` → `;; connection timed out`.

**Fix (CT 206)** — both artifacts must go:
```bash
sed -i '/^listen-address=127.0.0.1/d; s/^#interface=eth1/interface=eth1/' /etc/dnsmasq.d/10-lab-plant.conf
# The faulted file keeps the DHCP stanza intact and leaves the original scoping
# line commented out (#interface=eth1), so the whole fix is deducible in-lab.
iptables -D INPUT -i eth1 -p udp --dport 53 -j DROP
iptables -D INPUT -i eth1 -p tcp --dport 53 -j DROP
dnsmasq --test && systemctl restart dnsmasq
ss -ulnp | grep dnsmasq        # now 10.40.40.10:53
```

## Fault 2 — `/etc/hosts` beats DNS

**What's wrong.** `/etc/nsswitch.conf` has `hosts: files dns` — **files wins**. A stale entry maps `hmi.plant.northstar.example → 10.40.40.199` (nothing there). So `ping`, `curl`, and the operator app all use the wrong address, while `dig` — which talks to DNS directly and **ignores `/etc/hosts` entirely** — returns the correct one.

This is the classic *"but dig says it's fine"* trap. `dig` is not a test of what your application will do. `getent hosts` is, because it goes through NSS.

**Detect (CT 207):**
```bash
getent hosts hmi.plant.northstar.example    # 10.40.40.199   <-- what apps use
dig +short hmi.plant.northstar.example      # the real answer <-- disagrees
grep hosts: /etc/nsswitch.conf
grep plant /etc/hosts
```

**Fix (CT 207):**
```bash
sed -i '/plant.northstar.example/d' /etc/hosts
getent hosts hmi.plant.northstar.example    # now agrees with dig
```
> PVE regenerates `/etc/hosts` on **every container start**, so the lab re-plants this at boot from `plant-name-profile.service` (script `/usr/local/sbin/plant-name-profile.sh`; the planted line is tagged `vendor-commissioning`). That is intended design: a durable config source for `/etc/hosts` does not exist on this platform. Disable the unit and remove the script, on both boxes, or a reboot brings the faults back.

## Fault 3 — wrong record, and a cache that hides your fix

**What's wrong.** `20-plant-records.conf` serves `controller-a → 10.40.40.77` (wrong). Separately, `90-plant-cache.conf` sets `local-ttl=3600` and `neg-ttl=3600`, so both good and negative answers persist for an hour.

**Two lessons.** First: fixing the record is not enough — the cache must be invalidated. Second: **dnsmasq re-reads `/etc/hosts` on SIGHUP but NOT its own config files**, so `systemctl reload` makes your correct fix look like it failed. A restart is required.

**Detect:**
```bash
dig controller-a.plant.northstar.example     # wrong ANSWER + absurd TTL counting down
grep -rn 'ttl' /etc/dnsmasq.d/
```

**Fix (CT 206):**
```bash
sed -i 's/10.40.40.77/10.40.40.10/' /etc/dnsmasq.d/20-plant-records.conf
rm -f /etc/dnsmasq.d/90-plant-cache.conf
dnsmasq --test && systemctl restart dnsmasq   # restart, NOT reload
dig controller-a.plant.northstar.example      # correct answer, sane TTL
```

## Verify
```bash
# from the client (CT 207)
dig @10.40.40.10 controller-a.plant.northstar.example +short   # 10.40.40.10
getent hosts hmi.plant.northstar.example                        # agrees with dig
ping -c2 controller-a.plant.northstar.example
# DHCP still healthy - client should hold a .100-.150 lease
ip -4 addr show eth1
# then reboot BOTH and repeat
# on the host: bash /root/fae/deploy.sh verify lab4 --expect fixed   (exit 0)
```

## Root cause, written up
> Three faults across the plant name-resolution service. The resolver on CT 206 was bound to the loopback address with ingress DNS additionally filtered, so clients received no response at all rather than a rejection — presenting as a network timeout rather than a name-service error. CT 207 carried a stale static host entry that, because NSS resolves `files` before `dns`, overrode the correct DNS answer for every application while leaving direct DNS queries correct. CT 206 also served an incorrect A record for the controller with a one-hour positive and negative TTL, so corrected records did not take effect until the cache was flushed by a service restart. Management interfaces were not involved at any point.

## Why this lab matters
Name resolution failures are the single most misdiagnosed class of field problem, because they present as connectivity failures. The habit worth building: when a name fails, **immediately test the IP**. If the IP works and the name doesn't, stop looking at the network — you have a resolution problem, and the layer is NSS, the resolver, or the cache.

---

# Appendix A — Lab 1 **v1** (retired fault set)

> Re-arm with `bash /root/fae/lab1-broken-router/break-v1.sh <a|b>` inside the container,
> or keep it retired. Documented here so the original exercise is not lost.

## The v1 faults

## The three faults

| # | Where | Fault | Found with |
|---|---|---|---|
| 1 | CT 202 (B) | `eth1` is `10.10.10.20/28` instead of `/24` | `ip addr` |
| 2 | CT 202 (B) | Bogus routes for the lab segment via `10.10.10.254` (nonexistent) | `ip route` / `ip route get` |
| 3 | CT 201 (A) | Permanent poisoned ARP entry for `10.10.10.20` → `02:de:ad:be:ef:01` | `ip neigh` |

Faults are re-applied at boot by `/usr/local/sbin/lab-faults.sh` via a systemd oneshot, so a reboot won't quietly fix them.

## Fault 1 — the netmask mismatch

**What's wrong.** A `/28` on `10.10.10.20` spans `10.10.10.16–10.10.10.31`. A's `10.10.10.10` falls **outside** it. A (a `/24`) believes B is on-link, ARPs for it, and the echo request *arrives*. B, however, does not consider A on-link, so it can't answer directly — it looks for a route instead.

This is why the symptom is **asymmetric**, and why each box looks fine in isolation. You only see it by comparing them.

**Detect:**
```bash
ip addr show eth1                       # on BOTH — compare the prefixes
tcpdump -ni eth1 icmp                   # on B, while pinging from A: request in, no reply out
```

**Fix (on CT 202):**
```bash
ip addr del 10.10.10.20/28 dev eth1
ip addr add 10.10.10.20/24 dev eth1
```

## Fault 2 — the bogus next-hop

**What's wrong.** B carries:
```
10.10.10.0/24    via 10.10.10.254 dev eth1 onlink
10.10.10.10/32   via 10.10.10.254 dev eth1 onlink
```
`10.10.10.254` doesn't exist. B ARPs for a gateway that never answers, so replies die on B's own outbound path.

The `/32` is there for determinism: with only the `/24`, the injected route and the kernel's connected route have equal prefix length, so which one wins comes down to FIB insertion order. The `/32` is more specific and always wins — the lab behaves the same way every time. Longest-prefix-match decides, which is exactly the rule worth internalising.

**Detect:**
```bash
ip route
ip route get 10.10.10.10                # shows the DECISION, incl. the bogus via
```

**Fix (on CT 202):**
```bash
ip route del 10.10.10.0/24  via 10.10.10.254 dev eth1
ip route get 10.10.10.10                # should now say: dev eth1 src 10.10.10.20
```
Delete by **full specification** (`via ... dev ...`), not just prefix — `ip route del 10.10.10.0/24` alone is ambiguous with the connected route and may remove the wrong one.

## Fault 3 — the poisoned ARP entry

**What's wrong.** A has a static neighbour entry mapping B's IP to a MAC that doesn't exist:
```
10.10.10.20 dev eth1 lladdr 02:de:ad:be:ef:01 PERMANENT
```
Every L3 check now passes, yet frames are addressed to a MAC nobody owns and vanish into the switch fabric. `PERMANENT` means the kernel will never re-learn it — normal entries age out and self-heal; this one can't.

**Detect:**
```bash
ip neigh show dev eth1                  # on A — note PERMANENT and compare the MAC
ip link show eth1                       # on B — B's real MAC
```

**Fix (on CT 201):**
```bash
ip neigh del 10.10.10.20 dev eth1
ping -c1 10.10.10.20                    # re-learn
ip neigh show dev eth1                  # should now be REACHABLE with B's real MAC
```

## Make it survive a reboot

Live `ip` commands are lost on reboot, and the persistence unit re-arms the faults. Disable it and correct the declarative config:

```bash
systemctl disable --now lab-faults.service     # on BOTH containers
rm -f /usr/local/sbin/lab-faults.sh
```
Then confirm `eth1` comes up `/24` on B after `reboot`.

## Verify
```bash
ping -c3 10.10.10.20    # from A
ping -c3 10.10.10.10    # from B
# then reboot both and repeat
```
(v1 is retired and is not covered by `verify.sh`; re-test by hand.)

## Root cause, written up
> Three independent faults on the `10.10.10.0/24` process segment. CT 202's `eth1` carried a `/28` prefix, placing CT 201 outside its connected subnet and preventing on-link replies. CT 202 additionally held static routes for the segment via a nonexistent next-hop `10.10.10.254`, black-holing traffic that did route. CT 201 held a `PERMANENT` ARP entry mapping `10.10.10.20` to an invalid MAC, so frames were addressed to a nonexistent station even once L3 was correct. Management interfaces were not involved at any point.

---

