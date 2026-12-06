#!/bin/bash
#
# healthcheck.sh - Linux health check
#
# This script performs three administrative tasks:
#  1. Checks services are running or not
#  2. Checks disks to make sure they are below threshold
#  3. Checks logs for errors since last boot
#
#  Usage: sudo ./healthcheck.sh [--disk-threshold PERCENT] [--disk-mount-points PATH...] [--services NAME...] [--is-crontab] [--help]
#
#  Exit status: 0 all checks OK, 1 bad options, 2 at least one WARNING
#
#  Author: Trevor
#  Course: Linux Administration
#  Assignment: 1

# Add services you want to check are running
# Each service is separated by a space, tab or newline
# Fedora calls them crond and sshd, Ubuntu calls them cron and ssh. To make the
# defaults work on both, /etc/os-release tells us which distro this is: Ubuntu
# has ID=ubuntu and ID_LIKE=debian, so anything Debian based gets cron ssh and
# everything else (Fedora, RHEL) gets crond sshd. --services still overrides this.
#   - Testing: run with no options on Fedora (crond, sshd) and Ubuntu (cron, ssh)
if grep -qsE '^(ID|ID_LIKE)=.*debian' /etc/os-release; then
	SERVICES="cron ssh"
else
	SERVICES="crond sshd"
fi

# Add disk threshold number up to what is ok for the disk usage percent
DISK_THRESHOLD=50

# Add mount points of the disks to check
# Each mount point is separated by a space
# / and /boot work on both Fedora and Ubuntu. /home is only added when it's
# its own mount point: Fedora mounts /home separately (a btrfs subvolume), but
# on Ubuntu it's just a folder on /, so df would only repeat the / line.
# mountpoint -q checks this quietly, so this works on any install, not just
# these two distros. --disk-mount-points still overrides this.
#   - Testing: run with no options on Fedora (/, /boot, /home) and Ubuntu (/, /boot)
DISK_MOUNT_POINTS="/ /boot"
if mountpoint -q /home; then
	DISK_MOUNT_POINTS="$DISK_MOUNT_POINTS /home"
fi

# true when using option --is-crontab. Hides the usage help
IS_CRONTAB=false

# Set to true by any check that prints a WARNING, so the script can exit with 2
# at the end. This lets cron or another script tell a bad run from a good one.
WARNING_FOUND=false

# Print how to run the script
show_usage() {
	echo "Usage: sudo $0 [--disk-threshold PERCENT] [--disk-mount-points PATH...] [--services NAME...] [--is-crontab] [--help]"
	echo "Example: sudo ./healthcheck.sh --disk-threshold 90 --disk-mount-points / /boot --services sshd"
	# Root's crontab is needed: a normal user can't write to /var/log, and the
	# journal may not show every error without root, but admin users can see journals.
	echo "Crontab example (add with sudo crontab -e): 0 7 * * * /home/username/healthcheck.sh --is-crontab >> /var/log/healthcheck.log 2>&1"
	echo "  --disk-threshold PERCENT	warn when a disk is fuller than this, 0 to 100 (default: 50)"
	echo "  --disk-mount-points PATH...	disk mount points to check (default: / /boot, and /home if it's mounted separately)"
	echo "  --services NAME...		services to check are running (default: crond sshd, Ubuntu: cron ssh)"
	echo "  --is-crontab			cleaner output for cron logs (no usage help)"
	echo "  --help			show this usage information"
	echo "Exit status: 0 all checks OK, 1 bad options, 2 at least one WARNING"
}

# The validate_* functions check one setting each. On a bad value they print
# the error to stderr and return 1 instead of exiting, so the caller decides
# what happens next: the command line shows the usage and exits with 1.
# Keeping the rules in one place means every way of setting a value is
# checked the same way.

# Validate the disk threshold is a whole number from 0 to 100
#   - Testing: --disk-threshold abc (error), --disk-threshold 150 (error)
validate_disk_threshold() {
	# Only digits, so it can be compared as a number
	if ! [[ "$1" =~ ^[0-9]+$ ]]; then
		echo "Error: --disk-threshold needs a whole number" >&2
		return 1
	fi

	# A disk can't be more than 100% full, so a bigger number would mean
	# the disk check never warns.
	#   - Testing: --disk-threshold 100 (runs)
	if [ "$1" -gt 100 ]; then
		echo "Error: --disk-threshold must be from 0 to 100" >&2
		return 1
	fi
}

# Validate at least one service name was given
#   - Testing: --services with no names (error)
validate_services() {
	if [ -z "$1" ]; then
		echo "Error: --services needs at least one service name" >&2
		return 1
	fi
}

# Validate at least one mount point was given
#   - Testing: --disk-mount-points with no paths (error)
validate_disk_mount_points() {
	if [ -z "$1" ]; then
		echo "Error: --disk-mount-points needs at least one mount point" >&2
		return 1
	fi
}

# Read options from the command line
# $1 is always current value
# shift will remove that value making the new one $1
# It will loop until it has no more values
while [ $# -gt 0 ]; do
	case "$1" in
		--services)
			shift
			SERVICES=""
			while [ $# -gt 0 ] && [[ "$1" != --* ]]; do
				SERVICES="$SERVICES $1"
				shift
			done
			;;
		--disk-threshold)
			shift
			# Stop if the number was left out. Without this, the next option
			# (like --services) is taken as the threshold and the error is confusing.
			#   - Testing: --disk-threshold --services sshd (error about the threshold)
			if [ $# -eq 0 ] || [[ "$1" == --* ]]; then
				echo "Error: --disk-threshold needs a whole number" >&2
				show_usage >&2
				exit 1
			fi
			DISK_THRESHOLD="$1"
			shift
			;;
		--disk-mount-points)
			shift
			DISK_MOUNT_POINTS=""
			# Get the mount points until the end, or the next option
			while [ $# -gt 0 ] && [[ "$1" != --* ]]; do
				DISK_MOUNT_POINTS="$DISK_MOUNT_POINTS $1"
				shift
			done
			;;
		--is-crontab)
			IS_CRONTAB=true
			shift
			;;
		--help)
			show_usage
			exit 0
			;;
		*)
			echo "Error: unknown option $1" >&2
			show_usage >&2
			exit 1
			;;
	esac
done

# Validate the settings from the command line. The || chain stops at the
# first bad value, so only one error is printed, then the usage and exit 1.
if ! validate_disk_threshold "$DISK_THRESHOLD" ||
	! validate_services "$SERVICES" ||
	! validate_disk_mount_points "$DISK_MOUNT_POINTS"; then
	show_usage >&2
	exit 1
fi

# Task 1: Check that services are running
check_services() {
	echo "=== Services Check ==="

	# Check each set service and report if it's running or not.
	#   - Testing:
	#     "sudo systemctl stop crond" then run script (cron on Ubuntu).
	#     "sudo systemctl start crond" then run script (cron on Ubuntu).
	#
	# If it's not running, systemd's LoadState tells us if the service exists.
	# "not-found" means there is no such service, like a typo, or a name from
	# another distro (Ubuntu calls crond "cron"). Saying "not found" instead of
	# "not running" saves looking for a service that was never there.
	#   - Testing: --services sshd nosuchservice (nosuchservice was not found)
	for service in $SERVICES; do
		if systemctl is-active --quiet "$service"; then
			echo "OK	$service is running"
		elif [ "$(systemctl show -p LoadState --value "$service")" = "not-found" ]; then
			echo "WARNING	$service was not found"
			WARNING_FOUND=true
		else
			echo "WARNING	$service is not running"
			WARNING_FOUND=true
		fi
	done
}

# Task 2: Warn about disk over the threshold
check_disk() {
	echo "=== Disk Check ==="

	# Warn about mount points that don't exist, and only give df the ones that do.
	# Without this, df prints its own error and the missing mount point
	# never gets a WARNING line, so it gets missed in the cron log.
	#   - Testing: --disk-mount-points / /nope (/ is OK, /nope is a WARNING)
	existing_mount_points=""
	for mount_point in $DISK_MOUNT_POINTS; do
		if [ -d "$mount_point" ]; then
			existing_mount_points="$existing_mount_points $mount_point"
		else
			echo "WARNING	$mount_point does not exist"
			WARNING_FOUND=true
		fi
	done

	# Stop if none of them exist. df with no mount points would list every disk
	#   - Testing: --disk-mount-points /nope /nope2 (two WARNINGs, nothing else)
	if [ -z "$existing_mount_points" ]; then
		return
	fi

	# $existing_mount_points needs to be left without quotes around it so bash will
	# split them into each mount point for df
	# --output=pcent,target (only the percent with mount point)
	# tail -n +2 (skip the header line)
	# The df output is fed in at the bottom with < <(...) instead of piping it
	# into the while loop. A pipe runs the loop in a separate copy of the shell,
	# so WARNING_FOUND=true inside it would be lost when the loop ends.
	#   - Testing: --disk-threshold 1, then "echo $?" should print 2
	# The disable line below stops shellcheck warning about the unquoted
	# $existing_mount_points in the df at the bottom. It has to go above the
	# while because shellcheck counts the whole loop as one command.
	# shellcheck disable=SC2086
	while read -r usage_percent mount_point; do
		# Removes the % so the number can be compared
		usage=${usage_percent%\%}

		if [ "$usage" -gt "$DISK_THRESHOLD" ]; then
			echo "WARNING	$mount_point is at $usage_percent"
			WARNING_FOUND=true
		else
			echo "OK	$mount_point is at $usage_percent"
		fi
	done < <(df --output=pcent,target $existing_mount_points | tail -n +2)
}

# Task 3: Look for errors in the system log
check_logs() {
	echo "=== Log Check ==="

	# Warn if this user can't read the whole journal. Only root and users in the
	# wheel, adm or systemd-journal groups can see system errors. Anyone else only
	# sees their own logs, so the check below could say OK when there are errors.
	# $EUID is 0 for root. id -nG lists the user's groups, -w matches whole words.
	#   - Testing: cp healthcheck.sh /tmp/hc.sh, then
	#     "sudo -u nobody bash /tmp/hc.sh" (WARNING), "sudo bash /tmp/hc.sh" (no WARNING)
	if [ "$EUID" -ne 0 ] && ! id -nG | grep -qwE "wheel|adm|systemd-journal"; then
		echo "WARNING	Not run as root, errors from the system may be hidden"
		WARNING_FOUND=true
	fi

	# Count errors, json output was used because it's one line per entry
	error_count=$(journalctl -p err -o json -b | wc -l)

	if [ "$error_count" -eq 0 ]; then
		echo "OK	No errors since last boot"
	else
		echo "WARNING	Found $error_count errors since last boot"
		WARNING_FOUND=true
		echo "The errors are:"
		# -p err (priority is set to errors)
		# -b (only display since last boot)
		# --no-pager (do not use less just display it all)
		journalctl -p err -b --no-pager
	fi
}

# Run all three checks
echo "Health Check on $(date)"
echo

# Display the usage helper unless you are using crontabs to run it
if [ "$IS_CRONTAB" = false ]; then
	show_usage
	echo
fi

check_services
echo
check_disk
echo
check_logs

# Exit with 2 if any check printed a WARNING, 0 if everything was OK
#   - Testing: run the script, then "echo $?"
if [ "$WARNING_FOUND" = true ]; then
	exit 2
fi
exit 0
