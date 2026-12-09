# linux-healthcheck

`healthcheck.sh` is a Bash health check for Fedora and will work on Ubuntu. It does three things:
checks that services are running, warns when a disk is over a usage threshold,
and reports journal errors since last boot. Written for the Linux Administration
course, Assignment 1.

## Environment
- Edited on Windows in PhpStorm; the script runs on two Hyper-V VMs:
  **Fedora 45** (primary) and **Ubuntu Server 26** (second distro).
  Never run it on Windows. Run it on the VMs:
  `ssh trevor@fedora 'cd ~/dev/linux-healthcheck && bash ./healthcheck.sh'`
  `ssh trevor@ubuntu 'cd ~/dev/linux-healthcheck && bash ./healthcheck.sh'`
  (`ubuntu` is a Host alias in the Windows `~/.ssh/config`; it sets the
  key and points at `ubuntu26server.mshome.net`.)
- With sudo (full journal access, as it will run in production) no sudo password is needed:
  `ssh -t trevor@fedora 'cd ~/dev/linux-healthcheck && sudo bash ./healthcheck.sh'`
  `ssh -t trevor@ubuntu 'cd ~/dev/linux-healthcheck && sudo bash ./healthcheck.sh'`
- PhpStorm uploads on save to Fedora unless PhpStorm is closed. Ubuntu is not
  synced by PhpStorm, and if you edit files outside PhpStorm, sync first:
  `scp healthcheck.sh trevor@fedora:~/dev/linux-healthcheck/`
  `scp healthcheck.sh trevor@ubuntu:~/dev/linux-healthcheck/`
- If `~/dev/linux-healthcheck` doesn't exist on a VM, create it before syncing
  (no need to ask; it's in the home folder and changes nothing else):
  `ssh trevor@ubuntu 'mkdir -p ~/dev/linux-healthcheck'`
- Ubuntu names the services `cron` and `ssh`. The script picks the default
  names from `/etc/os-release`, so test a no-options run on both VMs after
  changing that. `sshd` also works on Ubuntu as an alias for `ssh`; `crond` doesn't.
- shellcheck is only installed on Fedora, so lint there.
- Git lives on Windows only. The VM copies are disposable.

## Style (match the existing script)
- `#!/bin/bash`, tab indentation, LF line endings (enforced by .gitattributes).
- Settings are uppercase globals at the top with a comment explaining each.
- Each task is its own `check_*` function. All code apart from the settings
  is in functions; `main` at the bottom calls them in order, so it reads
  as an outline. New steps get a named function called from `main`.
- Variables set inside a function are declared `local` on its first line.
  Declare them before assigning from a command (`local x=$(cmd)` hides the
  command's exit status). `answer` stays global: it's how `ask` returns.
- Output lines are `OK<TAB>message` or `WARNING<TAB>message`, under
  `=== Section ===` headers. Keep this format; cron logs are read with it.
  Print them with `report_ok` and `report_warning`, never a bare `echo`.
- Errors go to stderr with `print_error`, followed by `show_usage >&2` and `exit 1`.
- Exit status: 0 all checks OK, 1 bad options, 2 at least one WARNING.
  `report_warning` sets `WARNING_FOUND=true`. Don't call it inside `$(...)`
  or pipe into a `while` loop that calls it (both run in a subshell and the
  flag is lost); feed
  the loop with `done < <(...)` instead. `check_disk` feeds its `read` the
  same way.
- Each function gets a short comment saying what it does, plus its arguments
  if they aren't obvious. Inside the code, comment only what's tricky, and
  say *why*. Use as few lines as the point needs, usually one; don't pad
  comments out to match each other. Don't explain what the code or a
  command's flags do, and don't add `# - Testing:` lines; test steps go in
  "Checking changes" below.
  Keep the header block (author, course, assignment) and update its task list
  and Usage line when options change.
- When adding an option, update all three: the argument parser, `show_usage`,
  and the Usage line in the header.
- `$SERVICES` and `$DISK_MOUNT_POINTS` are deliberately unquoted in `for` so
  they split into words. Don't "fix" that.
- Don't add `set -euo pipefail` without asking; the script isn't written for it.

## Checking changes
- Lint on Fedora: `ssh trevor@fedora 'cd ~/dev/linux-healthcheck && shellcheck healthcheck.sh'`
  It should print nothing, with no `# shellcheck disable` lines added.
- Then run these on Fedora, and on Ubuntu for anything that touches services,
  disks or the journal, and confirm the output and exit code (`echo $?`):
    - no options (defaults, usage shown at top). Services are `crond sshd` on
      Fedora and `cron ssh` on Ubuntu. Disks are `/ /boot /home` on Fedora
      (`/home` is its own mount) and `/ /boot` on Ubuntu. Exits 2 if the
      journal has errors since boot (varies by boot, on either VM); that's
      expected.
    - `--help` (usage only, exit 0)
    - `--is-crontab` (no usage block)
    - `--disk-threshold 1` (every disk should WARN, exit 2)
    - `--disk-threshold 100` (runs, disks OK)
    - `--disk-threshold 007` (runs, same as 7)
    - `--services sshd nosuchservice` (one OK, one WARNING, exit 2)
    - `--services -a` (`WARNING -a was not found`, no systemctl error)
    - `--disk-mount-points / /nope` (/ OK, `WARNING /nope does not exist`, exit 2)
    - `--disk-mount-points /nope /nope2` (two WARNINGs only, no full `df` list)
    - `--disk-mount-points /etc/passwd` (`WARNING /etc/passwd is not a folder`)
    - `--disk-mount-points / /etc /home/trevor` (`/ is at`, `/etc (on /) is
      at`; on Fedora `/home/trevor (on /home) is at`, on Ubuntu `(on /)`)
    - `--disk-mount-points /proc` (`WARNING /proc has no disk usage to check`)
    - `--disk-mount-points /boot/ //boot` (`/boot/ is at`, `//boot is at`, no `(on /boot)`)
    - `--menu` needs a terminal: use `ssh -t` and type the keys. To script
      it, run it under Python's `pty` module (`script` isn't installed on
      Fedora; Ubuntu has it, but don't install it). Check: changing 1, 2
      and 3 then `r` prints a `Command:` line with all three values and
      runs with them (exit 0 or 2) with no usage block, and running that
      line on its own gives the same results, also from another folder like
      `/` (the line is
      `bash` plus the full path, and starts with `sudo` only when run with
      sudo); `q` runs no
      checks (exit 0); threshold `abc` or `150` prints the error and asks
      again; Enter keeps a value; an unknown choice prints an error;
      2 then `--bogus` prints an error and asks again; Ctrl+D at `Choose:`
      exits 0.
    - `--menu --disk-threshold 80` (menu starts at 80)
    - `--menu --is-crontab` (no menu, checks run)
    - `--menu < /dev/null` (no terminal: note on stderr, no menu, checks run)
    - `--menu > out.txt` (menu on the screen; the file has the title, then
      the `Command:` line, then the checks, no menu and no usage). Run it
      twice with `>>`: each `Command:` line sits under its own title.
    - colors: with `ssh -t` OK is green, WARNING yellow, Error red; without
      `-t`, or piped through `| cat`, there are no color codes
    - journal access: `cp healthcheck.sh /tmp/hc.sh`, then
      `sudo -u nobody bash /tmp/hc.sh` (`WARNING Not run as root`) and
      `sudo bash /tmp/hc.sh` (no such WARNING); delete `/tmp/hc.sh` after
    - a stopped service: ask first (it changes the VM), then stop `crond`
      (`cron` on Ubuntu), run (`is not running`), and start it again
    - bad input: `--disk-threshold abc`, `--disk-threshold 150`,
      `--disk-threshold 99999999999999999999`,
      `--disk-threshold --services sshd`, `--services` with no names,
      `--services ""`, `--services " "`,
      `--disk-mount-points` with no paths, `--bogus` (each must print an
      error to stderr and exit 1)
- To check exit 0, run with no options. Whether the journal has errors since
  boot changes from boot to boot, so check first. If it has errors, put a fake
  `journalctl` that prints nothing first on PATH (in `/tmp`, without sudo) and
  delete it afterwards. Don't clear the real journal.

## Rules
- One feature per commit. Don't commit or push unless I ask.
- Commit messages are one short line like mine, under 50 characters,
  lowercase, no body and no "like ..." examples: `add --menu`,
  `warn when journal can't be read`. Keep the `Co-Authored-By` line.
- Ask before anything that changes either VM: stopping/starting services,
  installing packages, editing /etc or crontab, rebooting.