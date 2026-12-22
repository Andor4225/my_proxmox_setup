#!/usr/bin/env python3
"""Derive the lab3 answer key from generated logs (host-side tool, never shipped
into CT 205). Usage: lab3-answer-key.py <logdir>   (dir holding syslog, syslog.1.gz,
auth.log as written by gen-syslog.sh). Output is the exact text embedded in SOLUTIONS.md.

Episode = consecutive events of one class with gaps <= GAP seconds. Timestamps are
turned into seconds from (month, day, h, m, s) with a fixed year, which is enough
because every file sits inside one non-wrapping span."""
import gzip, re, sys
from collections import Counter

GAP = 900
MINEV = 3
MON = {m: i for i, m in enumerate("Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split(), 1)}
MLEN = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
LINE = re.compile(r'^(?P<mon>[A-Z][a-z]{2})\s+(?P<day>\d{1,2})\s+(?P<h>\d{2}):(?P<m>\d{2}):(?P<s>\d{2})\s+(?P<host>\S+)\s+(?P<proc>[^:\[]+)(?:\[(?P<pid>\d+)\])?:\s*(?P<msg>.*)$')
CLASSES = {
    "nic_flap": re.compile(r'NIC Link is (Down|Up)', re.I),
    "tcp_error": re.compile(r'\bTCP\b.*(retransmi|timeout|SYN flooding)|nf_conntrack.*table full', re.I),
    "usb_drop": re.compile(r'usb .*disconnect', re.I),
    "oom_disk": re.compile(r'Out of memory|blk_update_request.*I/O error|EXT4-fs error', re.I),
}

def secs(d):
    mo = MON[d["mon"]]
    return (sum(MLEN[:mo - 1]) + int(d["day"]) - 1) * 86400 + int(d["h"]) * 3600 + int(d["m"]) * 60 + int(d["s"])

def stamp(t):
    day, rem = divmod(t, 86400)
    mo = 1
    while day >= MLEN[mo - 1]:
        day -= MLEN[mo - 1]; mo += 1
    names = list(MON)
    return "%s %2d %02d:%02d:%02d" % (names[mo - 1], day + 1, rem // 3600, rem % 3600 // 60, rem % 60)

def lines(path):
    op = gzip.open if path.endswith(".gz") else open
    with op(path, "rt", encoding="utf-8", errors="replace") as fh:
        for ln in fh:
            yield ln.rstrip("\n")

def episodes(times):
    out, cur = [], []
    for t in sorted(times):
        if cur and t - cur[-1] > GAP:
            out.append(cur); cur = []
        cur.append(t)
    if cur: out.append(cur)
    return out

def main(logdir):
    ev = {k: [] for k in CLASSES}
    per_file, malformed = {}, Counter()
    for name in ("syslog.1.gz", "syslog"):
        for ln in lines("%s/%s" % (logdir, name)):
            m = LINE.match(ln) if ln.strip() else None
            if not m or m.group("mon") not in MON:
                malformed[name] += 1; continue
            for k, rx in CLASSES.items():
                if rx.search(m.group("msg")):
                    ev[k].append(secs(m.groupdict())); per_file[(name, k)] = per_file.get((name, k), 0) + 1
                    break
    print("LINES  syslog=%d syslog.1.gz=%d auth.log=%d" % tuple(sum(1 for _ in lines("%s/%s" % (logdir, n))) for n in ("syslog", "syslog.1.gz", "auth.log")))
    print("MALFORMED (unparseable by the reference regex)  syslog=%d syslog.1.gz=%d" % (malformed["syslog"], malformed["syslog.1.gz"]))
    print("CLASS COUNTS (live syslog / rotated / total)")
    for k in CLASSES:
        a, b = per_file.get(("syslog", k), 0), per_file.get(("syslog.1.gz", k), 0)
        print("  %-9s %5d / %5d / %5d" % (k, a, b, a + b))
    print("EPISODES (gap > %d s starts a new one; episodes of >= %d events): class  start - end  events" % (GAP, MINEV))
    for k in CLASSES:
        eps = episodes(ev[k])
        for e in eps:
            if len(e) >= MINEV:
                print("  %-9s %s - %s  %3d" % (k, stamp(e[0]), stamp(e[-1]), len(e)))
        print("  (%s: %d stray event(s) in episodes smaller than %d, ignore)" % (k, sum(len(e) for e in eps if len(e) < MINEV), MINEV))
    flap = episodes(ev["nic_flap"])
    fails = []
    for ln in lines("%s/auth.log" % logdir):
        m = LINE.match(ln) if ln.strip() else None
        if m and m.group("mon") in MON and ("Failed password" in ln or "authentication failure" in ln):
            fails.append(secs(m.groupdict()))
    print("AUTH FAILURES total=%d" % len(fails))
    print("CORRELATION: auth failures inside each link-flap episode (+/- 5 min)")
    for e in flap:
        n = sum(1 for t in fails if e[0] - 300 <= t <= e[-1] + 300)
        print("  %s - %s  flaps=%3d  auth_failures=%3d" % (stamp(e[0]), stamp(e[-1]), len(e), n))

main(sys.argv[1])
