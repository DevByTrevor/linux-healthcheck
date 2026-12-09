# healthcheck.sh

[![License: MIT](https://img.shields.io/github/license/DevByTrevor/linux-healthcheck)](LICENSE)
[![Bash](https://img.shields.io/badge/language-Bash-4EAA25?logo=gnubash&logoColor=white)](healthcheck.sh)
[![Tested on Fedora 45 Workstation](https://img.shields.io/badge/tested%20on-Fedora%2045%20Workstation-51A2DA?logo=fedora&logoColor=white)](https://fedoraproject.org/workstation/)
[![Tested on Ubuntu Server 26.04 LTS](https://img.shields.io/badge/tested%20on-Ubuntu%20Server%2026.04%20LTS-E95420?logo=ubuntu&logoColor=white)](https://ubuntu.com/server)
[![ShellCheck](https://github.com/DevByTrevor/linux-healthcheck/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/DevByTrevor/linux-healthcheck/actions/workflows/shellcheck.yml)

A Bash health check for Fedora that also works on Ubuntu. Written for the
Linux Administration course, Assignment 1.

It does three checks and prints `OK` or `WARNING` for each result:

1. **Services:** checks that each service is running (default: `crond sshd`,
   or `cron ssh` on Ubuntu).
2. **Disks:** warns when a disk is fuller than the threshold (default: 50%)
   or a mount point doesn't exist or isn't a folder (default mount points:
   `/ /boot`, plus `/home` when it's mounted separately, as on Fedora).
3. **Logs:** counts errors in the journal since the last boot and lists them.

## How it was made

I started this the way most of us start: SSH'd into a Fedora VM, I created the
script in vim, wrote some code and ran it. Then I added a new feature and ran it
again, and if it broke, I fixed it and kept going. Over two days that was about 110 trips into vim, about 110 runs, and
around 50 small commits pushed to GitHub (yes, I had AI total up my fedora
command line history), one change at a time (service check, then OK/WARNING
messages, then disk usage, then the journal, then options).

[This is the script as I left it](https://github.com/DevByTrevor/linux-healthcheck/blob/f08758b86df751f461f7a9f0c0ec99a13fa9c2d6/healthcheck.sh)
at my last hand-written commit (`f08758b`, "send error to stderr"): 179 lines,
all three checks working, with options and comments.

Then I changed how I worked. I set up PhpStorm on Windows to upload the file
to the VM on auto save, and wrote a `CLAUDE.md` with claudes help that
describes the project, the coding style, how to test on both VMs, and my
rules: one feature per commit, nothing is committed until I say so, and ask
before changing anything on the VMs. From there I used Claude Code for agentic
coding, and the loop got a lot faster:

1. I asked for a feature or a fix.
2. Claude made the change and tested it on both the Fedora and Ubuntu VMs
   over SSH.
3. I reviewed every change in PhpStorm's commit diff, changed anything I
   didn't like, and ran the script on the VMs myself to make sure it worked.
4. Once I was happy with it, I told Claude to commit it. No more typing
   `git add .` and `git commit -m "..."` every few minutes.

Claude did the typing; I decided what went in. Those commits have a
`Co-Authored-By: Claude` line, so you can see in the history exactly where
the AI part starts.

At that point I asked claude to find the things I just missed and it picked
up exit codes. From there I asked it about input checking, got it to write
support for Ubuntu support, and the warning when it isn't run as root. Not
everything worked on the first try. When we went after the boot errors at the
bottom of this page, the first kernel fix we tried did nothing. We tested it,
saw it fail, read the kernel source, and found the right function to turn
off. Testing every change on the real VMs is what made it work.

I really enjoyed the start. I learned each command from its `man` page and
set up the structure of the script myself. When I brought AI in, it had
something to build on, and it followed the way I had already laid things out.

## Usage

```
sudo ./healthcheck.sh [--disk-threshold PERCENT] [--disk-mount-points PATH...] [--services NAME...] [--menu] [--is-crontab] [--help]
```

| Option | What it does |
|---|---|
| `--disk-threshold PERCENT` | Warn when a disk is fuller than this, 0 to 100 (default: 50) |
| `--disk-mount-points PATH...` | Mount points to check (default: `/ /boot`, plus `/home` if mounted separately) |
| `--services NAME...` | Services to check (default: `crond sshd`, Ubuntu: `cron ssh`) |
| `--menu` | Change the settings from a menu, then run the checks (needs a terminal) |
| `--is-crontab` | Hide the usage help and skip the menu, for cleaner cron logs |
| `--help` | Show the usage help and exit |

Examples:

Run with the defaults:

```
sudo ./healthcheck.sh
```

Set the threshold, mount points and services:

```
sudo ./healthcheck.sh --disk-threshold 90 --disk-mount-points / /boot --services sshd
```

`--disk-mount-points` also takes a folder that isn't a mount point, like
`/etc`. The script checks the disk the folder is on, and shows that disk's
mount point in brackets after the folder (paths cannot have spaces):

```
sudo ./healthcheck.sh --disk-mount-points /etc
```

The Disk Check section shows:

```
=== Disk Check ===
OK	/etc (on /) is at 6%
```

Pick the settings from a menu. Options given with it are the starting values:

```
sudo ./healthcheck.sh --menu
```

```
=== Health Check Menu ===
1) Disk threshold:  50
2) Services:        crond sshd
3) Mount points:    / /boot /home
r) Run checks
q) Quit
Choose:
```

Pick 1 to 3 to change a setting (Enter keeps the current value, and a bad
value shows the error and asks again), `r` to run
the checks with them, or `q` to quit without running. Under the
`Health Check on` title, `r` prints the command line that gives the same
settings without the menu,
ready to run again or to put in a crontab with `--is-crontab`. It uses `bash`
and the script's full path, so it works from any folder even if the script
isn't executable. It starts with `sudo` only if the menu was run with `sudo`:

```
Command: sudo bash /home/username/healthcheck.sh --disk-threshold 80 --disk-mount-points / /boot /home --services sshd
```

To keep the results, send the output to a file. The menu stays on the
screen, and the file gets the title, the `Command:` line and the checks, in
that order, so runs added with `>>` keep each `Command:` line with its own
checks. The usage help is left out after the menu, since the `Command:` line
shows the settings:

```
sudo ./healthcheck.sh --menu > healthcheck.txt
```

Over ssh, use `ssh -t` so
the script gets a terminal to read from. Without one, or with `--is-crontab`,
the menu is skipped and the checks run as normal.

Run it with `sudo`. Without root (or the `wheel`, `adm` or `systemd-journal`
group) the journal hides system errors, and the script warns about that.
If the journal can't be read at all, the Log Check gives a WARNING instead
of saying there are no errors.

### Ubuntu

Ubuntu names the services `cron` and `ssh` instead of `crond` and `sshd`. The
script reads `/etc/os-release` and picks the right names, so no options are
needed. Anything Debian based gets the Ubuntu names.

### Running it from cron

Add it to root's crontab with `sudo crontab -e`. A normal user's crontab can't
write to `/var/log`. The line starts with `bash` so it works even if the
script isn't executable:

```
0 7 * * * bash /home/username/healthcheck.sh --is-crontab >> /var/log/healthcheck.log 2>&1
```

### Example output

From `sudo ./healthcheck.sh --is-crontab` on a system with no problems:

```
Health Check on Fri 04 Dec 2026 09:47:59 PM AST

=== Services Check ===
OK	crond is running
OK	sshd is running

=== Disk Check ===
OK	/ is at 6%
OK	/boot is at 30%
OK	/home is at 6%

=== Log Check ===
OK	No errors since last boot
```

### Exit status

| Code | Meaning |
|---|---|
| 0 | All checks OK, or nothing was checked (`--help`, or `q` in the menu) |
| 1 | Bad options: the command is wrong (the error is printed to stderr) |
| 2 | At least one check gave a WARNING: the machine needs a look |

People read the `OK` and `WARNING` lines, but cron, other scripts and
monitoring tools only look at the exit code. Codes 1 and 2 are kept apart
so a typo in your crontab doesn't look like a full disk.

See the code of the last run with `echo $?`:

```
sudo ./healthcheck.sh --is-crontab; echo $?
```

Mail root only when something is wrong. Use this line in root's crontab in
place of the one under "Running it from cron". It still writes every run 
to the log, and the mail says whether the code was 1 or 2:

```
0 7 * * * bash /home/username/healthcheck.sh --is-crontab >> /var/log/healthcheck.log 2>&1 || echo "healthcheck exited with $? on $(hostname), see /var/log/healthcheck.log" | mail -s "healthcheck problem" root
```

This needs the `mail` command, which neither distro installs by default, and
`postfix` to deliver it. Read root's mail on the machine with
`sudo mail -u root` (plain `sudo mail` opens your own mailbox on Fedora).

The install steps below are for a test VM.

On Ubuntu, `bsd-mailx` is the small one. It installs `postfix` too; when asked,
pick "Local only":

```
sudo apt install bsd-mailx
```

On Fedora, install both:

```
sudo dnf install s-nail postfix
```

Then start postfix:

```
sudo systemctl enable --now postfix
```

React to each code in your own script:

```
output=$(sudo ./healthcheck.sh --is-crontab 2>&1)
case $? in
	0) echo "All good" ;;
	1) echo "Fix the options, the checks didn't run" ;;
	2) echo "Something needs attention:"; echo "$output" | grep WARNING ;;
esac
```

## Fedora in a Hyper-V VM

Only for a Fedora VM on Hyper-V, not a physical server. If the Log Check shows
these two errors on every boot:

```
=== Log Check ===
WARNING	Found 2 errors since last boot
The errors are:
Dec 05 14:15:22 fedora kernel: virt/tdx: TDX not supported by the host platform
Dec 05 14:15:30 fedora virtqemud[900]: Unable to open /dev/kvm: No such file or directory
```

### `/dev/kvm` error

Fix:

```
sudo systemctl disable --now virtqemud.service virtqemud.socket virtqemud-ro.socket virtqemud-admin.socket
```

Undo:

```
sudo systemctl enable --now virtqemud.socket virtqemud-ro.socket virtqemud-admin.socket virtqemud.service
```

### TDX error

Fix (then reboot):

```
sudo grubby --update-kernel=ALL --args="initcall_blacklist=tdx_enable"
```

Undo (then reboot):

```
sudo grubby --update-kernel=ALL --remove-args="initcall_blacklist=tdx_enable"
```

