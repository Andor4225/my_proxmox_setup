# Spoiler-level notes (no flag values, masked)
- CT 212: the SUID statuscheck PATH hijack gives a root shell; /root/flag1..4.txt and /root/flags.txt are all root-only in one directory, so that single escalation reads every privesc flag. Cron backup.sh is mode 0777 run by root every 2 min (twice, via root crontab and /etc/crontab). Sudo rule allows a vim edit of the app log, which escapes to root.
- CT 211: the SSRF fetch strips a file:// prefix and reads the path, so it can read /etc/ctf_internal_flag.txt (intended) but also /opt/ctf/webapp/app.py, database.db and admin_cookie.txt (644).
- CT 213: stego flag is in the PNG and the setup self-check finds it with `strings | grep`, so one standard command solves it. XOR key s3cr3t sits in a User-Agent line placed at about line 50-80 of access.log and is also written in /root/flags.txt walkthrough text.
- CT 214: knock sequence 7000, 8000, 9000 is hinted in the anonymous FTP notes.txt; the debug console accepts a fixed phrase found in the FTP backup tarball.
- CT 215: POST /reset has no auth.
- Flag shapes: three web flags, FLAGX; the replacements keep per-position classes (a letter stays a lowercase letter, a digit stays a digit).
