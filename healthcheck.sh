#!/bin/bash
#
# healthcheck.sh - Linux health check
#
# This script performs three administrative tasks:
#  1. Checks services are running or not
#  2. Checks disks to make sure they are below threshold
#  3. Checks logs for errors since last boot
#
#  Usage: sudo ./healthcheck.sh [--disk-threshold PERCENT] [--disk-mount-points PATH...] [--services NAME...] [--menu] [--is-crontab] [--help]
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
# on Ubuntu it's just a folder on /, so checking it would only show the
# same disk and percent as / again.
# mountpoint -q checks this quietly, so this works on any install, not just
# these two distros. --disk-mount-points still overrides this.
#   - Testing: run with no options on Fedora (/, /boot, /home) and Ubuntu (/, /boot)
DISK_MOUNT_POINTS="/ /boot"
if mountpoint -q /home; then
	DISK_MOUNT_POINTS="$DISK_MOUNT_POINTS /home"
fi

# true when using option --is-crontab. Hides the usage help
IS_CRONTAB=false

# true when using option --menu. Shows a menu to change the settings before
# the checks run
IS_MENU=false

# Set to true once the menu has been used. The usage help is skipped then:
# the settings were just picked, and the Command: line shows them.
MENU_SHOWN=false

# Set to true by any check that prints a WARNING, so the script can exit with 2
# at the end. This lets cron or another script tell a bad run from a good one.
WARNING_FOUND=false

# Colors for the labels: green OK, yellow WARNING and red Error, so problems
# stand out on the screen. They're only used when the output goes to a
# terminal: [ -t 1 ] is true when standard output is the screen, [ -t 2 ] when
# standard error is. Cron writes to a log file, so the log keeps the plain
# OK<TAB>message lines without color codes (they would show up as ^[[32m).
# stderr has its own reset because it can be a terminal when stdout isn't,
# like --bogus > out.txt.
# \e[32m is green, 33 yellow, 31 red, and \e[0m goes back to normal.
#   - Testing: ssh -t (colors), then without -t or with "| cat" (no colors)
COLOR_OK=""
COLOR_WARNING=""
COLOR_RESET=""
COLOR_ERROR=""
COLOR_ERROR_RESET=""
if [ -t 1 ]; then
	COLOR_OK=$'\e[32m'
	COLOR_WARNING=$'\e[33m'
	COLOR_RESET=$'\e[0m'
fi
if [ -t 2 ]; then
	COLOR_ERROR=$'\e[31m'
	COLOR_ERROR_RESET=$'\e[0m'
fi

# Print one result line as OK<TAB>message or WARNING<TAB>message, the format
# the cron log is read with. report_warning also sets WARNING_FOUND, so a
# check can't print a WARNING and forget to make the script exit with 2.
# Don't call them inside $(...) or a pipe: those run in a copy of the shell,
# and the WARNING_FOUND set there is lost.
report_ok() {
	echo "${COLOR_OK}OK${COLOR_RESET}	$1"
}

report_warning() {
	echo "${COLOR_WARNING}WARNING${COLOR_RESET}	$1"
	WARNING_FOUND=true
}

# Print an error to stderr, in red when stderr is a terminal
print_error() {
	echo "${COLOR_ERROR}Error:${COLOR_ERROR_RESET} $1" >&2
}

# Print how to run the script
show_usage() {
	echo "Usage: sudo $0 [--disk-threshold PERCENT] [--disk-mount-points PATH...] [--services NAME...] [--menu] [--is-crontab] [--help]"
	echo "Example: sudo ./healthcheck.sh --disk-threshold 90 --disk-mount-points / /boot --services sshd"
	# Root's crontab is needed: a normal user can't write to /var/log, and the
	# journal may not show every error without root, but admin users can see journals.
	echo "Crontab example (add with sudo crontab -e): 0 7 * * * bash /home/username/healthcheck.sh --is-crontab >> /var/log/healthcheck.log 2>&1"
	echo "  --disk-threshold PERCENT	warn when a disk is fuller than this, 0 to 100 (default: 50)"
	echo "  --disk-mount-points PATH...	disk mount points to check (default: / /boot, and /home if it's mounted separately)"
	echo "  --services NAME...		services to check are running (default: crond sshd, Ubuntu: cron ssh)"
	echo "  --menu			change the settings from a menu, then run the checks (needs a terminal)"
	echo "  --is-crontab			cleaner output for cron logs (no usage help, no menu)"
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
		print_error "--disk-threshold needs a whole number"
		return 1
	fi

	# A disk can't be more than 100% full, so a bigger number would mean
	# the disk check never warns.
	# A number with more than 3 digits (not counting leading zeros) is over
	# 100 anyway, so it's stopped before [ sees it. A very long one is too big
	# for [ to compare: it prints "integer expected" and the error is skipped,
	# so the disks could never warn. Leading zeros are still fine, like 007.
	#   - Testing: --disk-threshold 100 (runs)
	#   - Testing: --disk-threshold 99999999999999999999 (error), 007 (runs)
	if ! [[ "$1" =~ ^0*[0-9]{1,3}$ ]] || [ "$1" -gt 100 ]; then
		print_error "--disk-threshold must be from 0 to 100"
		return 1
	fi
}

# Validate a list of words, like the services or mount points. Both have the
# same rules, only the error message is different:
#   $1 the list, $2 the option it's for, $3 what one word is called
validate_list() {
	# -z isn't enough: the option parser adds a space before each word, so
	# --services "" gives " ", which isn't empty but has no names in it, and
	# the check would skip everything and say all is OK. [[:space:]]* matches
	# only spaces, tabs and newlines, so the list must have something else.
	#   - Testing: --services with no names, "" or " " (error)
	if [[ "$1" =~ ^[[:space:]]*$ ]]; then
		print_error "$2 needs at least one $3"
		return 1
	fi

	# A word starting with -- would be read as an option when the menu's
	# Command: line is run again. The command line never gets here with one
	# (-- starts the next option), only the menu.
	#   - Testing: --menu, 2, then --bogus (error, asks again)
	if [[ "$1" =~ (^|[[:space:]])-- ]]; then
		print_error "$2 can't have a $3 starting with --"
		return 1
	fi
}

validate_services() {
	validate_list "$1" --services "service name"
}

validate_disk_mount_points() {
	validate_list "$1" --disk-mount-points "mount point"
}

# Ask a question and put the reply in $answer.
# read -a splits the reply into words and "${words[*]}" joins them back with
# single spaces, so extra spaces typed by accident don't matter.
# If the input ends (Ctrl+D) there is nothing more to read, so it exits with 0
# like q does. Without this the menu would keep asking forever.
#   - Testing: --menu, then Ctrl+D at "Choose:" (exits, "echo $?" prints 0)
ask() {
	local words
	if ! read -r -a words -p "$1"; then
		echo
		exit 0
	fi
	answer="${words[*]}"
}

# Show a menu to change the settings, used by --menu.
# The values from the command line (or the defaults) are the starting values,
# so --menu --services sshd starts with sshd.
# Pressing Enter without typing anything keeps the current value.
# A new value is checked by the validate_* functions, the same as on the
# command line, but a bad value asks again instead of exiting.
# r returns, so the checks run as normal and exit with 0 or 2 as usual.
# q exits with 0: nothing went wrong, the checks just weren't run (like --help).
#   - Testing: --menu, change each setting, then r (the checks use the new values)
#   - Testing: --menu, then q (no checks run, "echo $?" prints 0)
#   - Testing: --menu, 1, then abc and 150 (error, asks again), then 80
show_menu() {
	while true; do
		echo "=== Health Check Menu ==="
		# The ${SERVICES# } removes the space the option parser leaves at the front
		echo "1) Disk threshold:  $DISK_THRESHOLD"
		echo "2) Services:        ${SERVICES# }"
		echo "3) Mount points:    ${DISK_MOUNT_POINTS# }"
		echo "r) Run checks"
		echo "q) Quit"
		ask "Choose: "

		case "$answer" in
			1)
				# Ask again until the value is good or Enter is pressed
				while true; do
					ask "Disk threshold, 0 to 100 (Enter keeps $DISK_THRESHOLD): "
					if [ -z "$answer" ]; then
						break
					elif validate_disk_threshold "$answer"; then
						DISK_THRESHOLD="$answer"
						break
					fi
				done
				;;
			2)
				# Enter keeps the current services, so the value is never
				# empty. Ask again until the value is good, like 1 does.
				while true; do
					ask "Services, separated by spaces (Enter keeps the current ones): "
					if [ -z "$answer" ]; then
						break
					elif validate_services "$answer"; then
						SERVICES="$answer"
						break
					fi
				done
				;;
			3)
				# Same as 2, for the mount points
				while true; do
					ask "Mount points, separated by spaces (Enter keeps the current ones): "
					if [ -z "$answer" ]; then
						break
					elif validate_disk_mount_points "$answer"; then
						DISK_MOUNT_POINTS="$answer"
						break
					fi
				done
				;;
			r | R)
				return
				;;
			q | Q)
				exit 0
				;;
			*)
				print_error "unknown choice $answer"
				;;
		esac
		echo
	done
}

# Read the options from the command line into the settings at the top.
# $1 is always the current option, and shift removes it so the next one
# becomes $1. It loops until there are none left.
parse_command_line_options() {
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
					print_error "--disk-threshold needs a whole number"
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
			--menu)
				IS_MENU=true
				shift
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
				print_error "unknown option $1"
				show_usage >&2
				exit 1
				;;
		esac
	done
}

# Validate the settings from the command line. The || chain stops at the
# first bad value, so only one error is printed, then the usage and exit 1.
validate_settings_or_exit() {
	if ! validate_disk_threshold "$DISK_THRESHOLD" ||
		! validate_services "$SERVICES" ||
		! validate_disk_mount_points "$DISK_MOUNT_POINTS"; then
		show_usage >&2
		exit 1
	fi
}

# Print a command line that runs the script with the current settings,
# so a run set up another way (like the menu) can be repeated or pasted
# into a crontab (add --is-crontab). All three settings are printed, not
# only the changed ones, because the defaults are different on Fedora and Ubuntu.
#   - Testing: --menu, change each setting, then r (Command: line
#     matches the menu), then run that line and get the same results
# $1 is true to print it, like $MENU_SHOWN, so main stays one line per step.
# It's called after the title, so in a log appended with >> each Command:
# line sits with its own run instead of above the next run's title.
#   - Testing: --menu, r, >> out.txt twice (each Command: under its title)
print_equivalent_command_line() {
	local should_print="$1" sudo_prefix script_path

	if [ "$should_print" != true ]; then
		return
	fi

	# It starts with sudo only if this run used sudo, so the line repeats
	# the run as it was started. sudo sets $SUDO_USER and makes $EUID 0.
	#   - Testing: --menu then r (no sudo), sudo bash ./healthcheck.sh
	#     --menu then r (starts with sudo)
	sudo_prefix=""
	if [ "$EUID" -eq 0 ] && [ -n "$SUDO_USER" ]; then
		sudo_prefix="sudo "
	fi
	# bash and the full path, so the line works from any folder or a
	# crontab, even if the script isn't executable (chmod +x). %q puts a
	# \ before spaces and characters like " $ ` \ in the path, so a folder
	# like "my scripts" or "my $stuff" works (double quotes can't do $).
	printf -v script_path '%q' "$(realpath "$0")"
	echo "Command: ${sudo_prefix}bash $script_path --disk-threshold $DISK_THRESHOLD --disk-mount-points ${DISK_MOUNT_POINTS# } --services ${SERVICES# }"
	echo
}

# Show the menu if --menu was given, but never from cron. --is-crontab skips it,
# and so does having no terminal to type in: [ -t 0 ] is false when standard
# input isn't a keyboard, like under cron or ssh without -t. That way a crontab
# line with --menu by mistake still runs the checks instead of waiting for
# input that never comes. The note says why the menu didn't show.
#   - Testing: --menu --is-crontab (no menu, checks run)
#   - Testing: --menu < /dev/null (note on stderr, no menu, checks run)
run_menu_if_requested() {
	if [ "$IS_MENU" = false ] || [ "$IS_CRONTAB" = true ]; then
		return
	fi

	if ! [ -t 0 ]; then
		echo "Note: --menu needs a terminal, running the checks without it" >&2
		return
	fi

	# The menu goes to stderr, like read's prompts, so it stays on the
	# screen when the output goes to a file (--menu > out.txt)
	show_menu >&2
	MENU_SHOWN=true
}

# Task 1: Check that services are running
check_services() {
	local service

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
	# The -- tells systemctl that what follows is a name, so a name like -a
	# isn't read as one of its options.
	#   - Testing: --services -a (-a was not found)
	for service in $SERVICES; do
		if systemctl is-active --quiet -- "$service"; then
			report_ok "$service is running"
		elif [ "$(systemctl show -p LoadState --value -- "$service")" = "not-found" ]; then
			report_warning "$service was not found"
		else
			report_warning "$service is not running"
		fi
	done
}

# Task 2: Warn about disk over the threshold
check_disk() {
	local disk_mount_point_entered usage_percent real_mount_point mount_display_name usage

	echo "=== Disk Check ==="

	# Check each path on its own, so we always know which path a df line is
	# about. df reports the disk a path is on, so for a folder that isn't a
	# mount point, like /home/trevor, df's target column says /home. Printing
	# only that would hide what was asked for, so both are shown:
	#   OK	/home/trevor (on /home) is at 6%
	# It's not a WARNING: the disk the folder is on still gets checked, and
	# /boot is just a folder on / on some installs, so the defaults would warn.
	#   - Testing: --disk-mount-points / /etc /home/trevor (/ is OK,
	#     /etc (on /) and /home/trevor (on /home) are OK)
	for disk_mount_point_entered in $DISK_MOUNT_POINTS; do
		# Warn about paths that don't exist instead of giving them to df.
		# Without this, df prints its own error and the missing path
		# never gets a WARNING line, so it gets missed in the cron log.
		#   - Testing: --disk-mount-points / /nope (/ is OK, /nope is a WARNING)
		#   - Testing: --disk-mount-points /nope /nope2 (two WARNINGs, nothing else)
		# A file is there but isn't a mount point or folder, so say that
		# instead of "does not exist" (-e is true for anything that's there).
		#   - Testing: --disk-mount-points /etc/passwd (is not a folder)
		if ! [ -d "$disk_mount_point_entered" ]; then
			if [ -e "$disk_mount_point_entered" ]; then
				report_warning "$disk_mount_point_entered is not a folder"
			else
				report_warning "$disk_mount_point_entered does not exist"
			fi
			continue
		fi

		# --output=pcent,target (only the percent with mount point)
		# tail -n +2 (skip the header line)
		# read takes the one line that's left. It's fed with < <(...) instead
		# of a pipe, because a pipe runs read in a separate copy of the shell
		# and the variables would be empty afterwards.
		read -r usage_percent real_mount_point < <(df --output=pcent,target "$disk_mount_point_entered" | tail -n +2)

		# Name the path that was asked for, and add the mount point it's on
		# when that's different. realpath -s tidies the path first, so /boot/
		# or //boot still match /boot (-s leaves links as they are).
		#   - Testing: --disk-mount-points /boot/ (/boot/ is at, no "on")
		if [ "$(realpath -s "$disk_mount_point_entered")" = "$real_mount_point" ]; then
			mount_display_name="$disk_mount_point_entered"
		else
			mount_display_name="$disk_mount_point_entered (on $real_mount_point)"
		fi

		# Removes the % so the number can be compared
		usage=${usage_percent%\%}

		# Some mount points aren't real disks, like /proc, and df shows "-"
		# instead of a percent. "-" can't be compared as a number, so warn
		# and move on to the next one.
		#   - Testing: --disk-mount-points /proc (WARNING, no error from [)
		if ! [[ "$usage" =~ ^[0-9]+$ ]]; then
			report_warning "$mount_display_name has no disk usage to check"
			continue
		fi

		#   - Testing: --disk-threshold 1, then "echo $?" should print 2
		if [ "$usage" -gt "$DISK_THRESHOLD" ]; then
			report_warning "$mount_display_name is at $usage_percent"
		else
			report_ok "$mount_display_name is at $usage_percent"
		fi
	done
}

# Task 3: Look for errors in the system log
check_logs() {
	local journal_json error_count

	echo "=== Log Check ==="

	# Warn if this user can't read the whole journal. Only root and users in the
	# wheel, adm or systemd-journal groups can see system errors. Anyone else only
	# sees their own logs, so the check below could say OK when there are errors.
	# $EUID is 0 for root. id -nG lists the user's groups, -w matches whole words.
	#   - Testing: cp healthcheck.sh /tmp/hc.sh, then
	#     "sudo -u nobody bash /tmp/hc.sh" (WARNING), "sudo bash /tmp/hc.sh" (no WARNING)
	if [ "$EUID" -ne 0 ] && ! id -nG | grep -qwE "wheel|adm|systemd-journal"; then
		report_warning "Not run as root, errors from the system may be hidden"
	fi

	# Get the errors, json output was used because it's one line per entry.
	# If journalctl fails it prints nothing, which would look like "No
	# errors", so a failure is a WARNING instead.
	if ! journal_json=$(journalctl -p err -o json -b); then
		report_warning "Could not read the journal, errors were not checked"
		return
	fi

	# Count the lines that have something on them. grep -c . gives 0 when
	# there are no errors (wc -l would count the one empty line as 1).
	error_count=$(grep -c . <<< "$journal_json")

	if [ "$error_count" -eq 0 ]; then
		report_ok "No errors since last boot"
	else
		report_warning "Found $error_count errors since last boot"
		echo "The errors are:"
		# -p err (priority is set to errors)
		# -b (only display since last boot)
		# --no-pager (do not use less just display it all)
		journalctl -p err -b --no-pager
	fi
}

# Print the title line, then the usage help unless the script runs from
# cron or the menu was just used (the Command: line shows the settings then)
#   - Testing: --menu then r (no usage), --menu < /dev/null (usage shown)
print_title_and_usage() {
	echo "Health Check on $(date)"
	echo

	if [ "$IS_CRONTAB" = false ] && [ "$MENU_SHOWN" = false ]; then
		show_usage
		echo
	fi
}

# Exit with 2 if any check printed a WARNING, 0 if everything was OK
#   - Testing: run the script, then "echo $?"
exit_with_status_from_warnings() {
	if [ "$WARNING_FOUND" = true ]; then
		exit 2
	fi
	exit 0
}

# Read the settings, then run the three checks. Every step is a function
# above, so this reads as the order the script does things in.
main() {
	parse_command_line_options "$@"
	validate_settings_or_exit
	run_menu_if_requested

	print_title_and_usage
	print_equivalent_command_line "$MENU_SHOWN"
	check_services
	echo
	check_disk
	echo
	check_logs

	exit_with_status_from_warnings
}

main "$@"
