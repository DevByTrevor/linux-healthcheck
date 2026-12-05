# linux-healthcheck

`healthcheck.sh` is a Bash health check for Fedora and will work on Ubuntu. It does three things:
checks that services are running, warns when a disk is over a usage threshold,
and reports journal errors since last boot. Written for the Linux Administration
course, Assignment 1.

## Environment
- Edited on Windows in PhpStorm; the script **runs on a Fedora 45 Hyper-V VM**.
  Never run it on Windows. Run it on the VM:
  `ssh trevor@fedora 'cd ~/dev/linux-healthcheck && bash ./healthcheck.sh'`
- With sudo (full journal access, as it will run in production) no sudo password is needed:
  `ssh -t trevor@fedora 'cd ~/dev/linux-healthcheck && sudo bash ./healthcheck.sh'`
- PhpStorm uploads on save unless PhpStorm is closed. If you edit files outside PhpStorm, sync first:
  `scp healthcheck.sh trevor@fedora:~/dev/linux-healthcheck/`
- Git lives on Windows only. The VM copy is disposable.

## Style (match the existing script)
- `#!/bin/bash`, tab indentation, LF line endings (enforced by .gitattributes).
- Settings are uppercase globals at the top with a comment explaining each.
- Each task is its own `check_*` function, called at the bottom.
- Output lines are `OK<TAB>message` or `WARNING<TAB>message`, under
  `=== Section ===` headers. Keep this format; cron logs are read with it.
- Errors go to stderr, followed by `show_usage >&2` and `exit 1`.
- Exit status: 0 all checks OK, 1 bad options, 2 at least one WARNING. Any new
  `WARNING` line must also set `WARNING_FOUND=true`. Don't pipe into a `while`
  loop that sets it (the pipe runs it in a subshell and the flag is lost); feed
  the loop with `done < <(...)` instead, as `check_disk` does.
- Comments explain *why* and how to test, in plain language. Keep that level
  of commenting on new code. Keep the header block (author, course, assignment)
  and update its task list and Usage line when options change.
- When adding an option, update all three: the argument parser, `show_usage`,
  and the Usage line in the header.
- `$SERVICES`, `$DISK_MOUNT_POINTS` and `$existing_mount_points` are deliberately
  unquoted in `for` and `df` so they split into words. Don't "fix" that.
- Don't add `set -euo pipefail` without asking; the script isn't written for it.

## Checking changes
- Lint on the VM: `ssh trevor@fedora 'cd ~/dev/linux-healthcheck && shellcheck healthcheck.sh'`
  The only accepted warning is SC2086 on the intentional word splitting above
  (currently the `df ... $existing_mount_points` line).
- Then run these and confirm the output and exit code (`echo $?`):
    - no options (defaults, usage shown at top). The VM's journal has errors
      since boot, so this exits 2 there; that's expected.
    - `--help` (usage only, exit 0)
    - `--is-crontab` (no usage block)
    - `--disk-threshold 1` (every disk should WARN, exit 2)
    - `--disk-threshold 100` (runs, disks OK)
    - `--services sshd nosuchservice` (one OK, one WARNING, exit 2)
    - `--disk-mount-points / /nope` (/ OK, `WARNING /nope does not exist`, exit 2)
    - `--disk-mount-points /nope /nope2` (two WARNINGs only, no full `df` list)
    - bad input: `--disk-threshold abc`, `--disk-threshold 150`,
      `--disk-threshold --services sshd`, `--services` with no names,
      `--disk-mount-points` with no paths, `--bogus` (each must print an
      error to stderr and exit 1)
- To check exit 0 on the VM, which always has journal errors, put a fake
  `journalctl` that prints nothing first on PATH (in `/tmp`, without sudo) and
  delete it afterwards. Don't clear the real journal.

## Rules
- One feature per commit. Don't commit or push unless I ask.
- Ask before anything that changes the VM: stopping/starting services,
  installing packages, editing /etc or crontab, rebooting.