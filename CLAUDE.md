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
- Comments explain *why* and how to test, in plain language. Keep that level
  of commenting on new code. Keep the header block (author, course, assignment)
  and update its task list and Usage line when options change.
- When adding an option, update all three: the argument parser, `show_usage`,
  and the Usage line in the header.
- `$SERVICES` and `$DISK_MOUNT_POINTS` are deliberately unquoted in `for` and
  `df` so they split into words. Don't "fix" that.
- Don't add `set -euo pipefail` without asking; the script isn't written for it.

## Checking changes
- Lint on the VM: `ssh trevor@fedora 'cd ~/dev/linux-healthcheck && shellcheck healthcheck.sh'`
  The only accepted warnings are SC2086 on the intentional word splitting above.
- Then run these and confirm the output:
    - no options (defaults, usage shown at top)
    - `--help` (usage only, exit 0)
    - `--is-crontab` (no usage block)
    - `--disk-threshold 1` (every disk should WARN)
    - `--services sshd nosuchservice` (one OK, one WARNING)
    - bad input: `--disk-threshold abc`, `--services` with no names,
      `--bogus` (each must print an error and exit 1)

## Rules
- One feature per commit. Don't commit or push unless I ask.
- Ask before anything that changes the VM: stopping/starting services,
  installing packages, editing /etc or crontab, rebooting.