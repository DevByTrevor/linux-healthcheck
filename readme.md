# healthcheck.sh

A Bash health check for Fedora that also works on Ubuntu. Written for the
Linux Administration course, Assignment 1.

It does three checks and prints `OK` or `WARNING` for each result:

1. **Services:** checks that each service is running (default: `crond sshd`,
   or `cron ssh` on Ubuntu).
2. **Disks:** warns when a disk is fuller than the threshold (default: 50%)
   or a mount point doesn't exist (default mount points: `/ /boot`, plus
   `/home` when it's mounted separately, as on Fedora).
3. **Logs:** counts errors in the journal since the last boot and lists them.

## Usage

```
sudo ./healthcheck.sh [--disk-threshold PERCENT] [--disk-mount-points PATH...] [--services NAME...] [--is-crontab] [--help]
```

| Option | What it does |
|---|---|
| `--disk-threshold PERCENT` | Warn when a disk is fuller than this, 0 to 100 (default: 50) |
| `--disk-mount-points PATH...` | Mount points to check (default: `/ /boot`, plus `/home` if mounted separately) |
| `--services NAME...` | Services to check (default: `crond sshd`, Ubuntu: `cron ssh`) |
| `--is-crontab` | Hide the usage help, for cleaner cron logs |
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

Run it with `sudo`. Without root (or the `wheel`, `adm` or `systemd-journal`
group) the journal hides system errors, and the script warns about that.

### Ubuntu

Ubuntu names the services `cron` and `ssh` instead of `crond` and `sshd`. The
script reads `/etc/os-release` and picks the right names, so no options are
needed. Anything Debian based gets the Ubuntu names.

### Running it from cron

Add it to root's crontab with `sudo crontab -e`. A normal user's crontab can't
write to `/var/log`.

```
0 7 * * * /home/username/healthcheck.sh --is-crontab >> /var/log/healthcheck.log 2>&1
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
| 0 | All checks OK |
| 1 | Bad options (the error is printed to stderr) |
| 2 | At least one check gave a WARNING |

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

