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

# Services to check. Ubuntu and other Debian-based distros name them cron and ssh.
if grep -qsE '^(ID|ID_LIKE)=.*debian' /etc/os-release; then
	SERVICES="cron ssh"
else
	SERVICES="crond sshd"
fi

# Warn when a disk is fuller than this percent
DISK_THRESHOLD=50

# Mount points to check. /home only when it's its own mount, or it repeats /.
DISK_MOUNT_POINTS="/ /boot"
if mountpoint -q /home; then
	DISK_MOUNT_POINTS="$DISK_MOUNT_POINTS /home"
fi

# true with --is-crontab: no usage help, no menu
IS_CRONTAB=false

# true with --menu
IS_MENU=false

# true once the menu was used, so the usage help is skipped
MENU_SHOWN=false

# Set by report_warning, so the script exits with 2
WARNING_FOUND=false

# Colors only on a terminal, so cron logs don't get color codes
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

# Print OK/WARNING lines. Not inside $(...) or a pipe, or WARNING_FOUND is lost.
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
	# Root's crontab, because a normal user can't write to /var/log
	echo "Crontab example (add with sudo crontab -e): 0 7 * * * bash /home/username/healthcheck.sh --is-crontab >> /var/log/healthcheck.log 2>&1"
	echo "  --disk-threshold PERCENT	warn when a disk is fuller than this, 0 to 100 (default: 50)"
	echo "  --disk-mount-points PATH...	disk mount points to check (default: / /boot, and /home if it's mounted separately)"
	echo "  --services NAME...		services to check are running (default: crond sshd, Ubuntu: cron ssh)"
	echo "  --menu			change the settings from a menu, then run the checks (needs a terminal)"
	echo "  --is-crontab			cleaner output for cron logs (no usage help, no menu)"
	echo "  --help			show this usage information"
	echo "Exit status: 0 all checks OK, 1 bad options, 2 at least one WARNING"
}

# validate_* return 1 instead of exiting, so the menu can ask again

# Validate the disk threshold is a whole number from 0 to 100
validate_disk_threshold() {
	if ! [[ "$1" =~ ^[0-9]+$ ]]; then
		print_error "--disk-threshold needs a whole number"
		return 1
	fi

	# 3 digits at most: [ can't compare a very long number and would let it through
	if ! [[ "$1" =~ ^0*[0-9]{1,3}$ ]] || [ "$1" -gt 100 ]; then
		print_error "--disk-threshold must be from 0 to 100"
		return 1
	fi
}

# Validate a list of words, like the services or mount points
#   $1 the list, $2 the option it's for, $3 what one word is called
validate_list() {
	# Only spaces counts as empty, because the parser turns --services "" into " "
	if [[ "$1" =~ ^[[:space:]]*$ ]]; then
		print_error "$2 needs at least one $3"
		return 1
	fi

	# Stops the menu adding a word starting with --, which breaks the Command: line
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

# Ask a question and put the reply in $answer. Ctrl+D quits like q.
ask() {
	local words
	if ! read -r -a words -p "$1"; then
		echo
		exit 0
	fi
	answer="${words[*]}"
}

# Show a menu to change the settings before the checks run
show_menu() {
	while true; do
		echo "=== Health Check Menu ==="
		echo "1) Disk threshold:  $DISK_THRESHOLD"
		# ${...# } removes the space the parser leaves at the front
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
				# Same as 1, for the services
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
				# Same as 1, for the mount points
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

# Read the command line options into the settings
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
				# A missing number would take the next option as the threshold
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

# Validate the command line settings, stopping at the first bad one
validate_settings_or_exit() {
	if ! validate_disk_threshold "$DISK_THRESHOLD" ||
		! validate_services "$SERVICES" ||
		! validate_disk_mount_points "$DISK_MOUNT_POINTS"; then
		show_usage >&2
		exit 1
	fi
}

# Print a command line that repeats this run, when $1 is true. It has all
# three settings because the defaults differ between Fedora and Ubuntu.
print_equivalent_command_line() {
	local should_print="$1" sudo_prefix script_path

	if [ "$should_print" != true ]; then
		return
	fi

	# sudo only if this run used it
	sudo_prefix=""
	if [ "$EUID" -eq 0 ] && [ -n "$SUDO_USER" ]; then
		sudo_prefix="sudo "
	fi
	# bash and the full path work from any folder, even without chmod +x
	printf -v script_path '%q' "$(realpath "$0")"
	echo "Command: ${sudo_prefix}bash $script_path --disk-threshold $DISK_THRESHOLD --disk-mount-points ${DISK_MOUNT_POINTS# } --services ${SERVICES# }"
	echo
}

# Show the menu with --menu, but never from cron or without a terminal
run_menu_if_requested() {
	if [ "$IS_MENU" = false ] || [ "$IS_CRONTAB" = true ]; then
		return
	fi

	if ! [ -t 0 ]; then
		echo "Note: --menu needs a terminal, running the checks without it" >&2
		return
	fi

	# To stderr, so it stays on the screen with --menu > out.txt
	show_menu >&2
	MENU_SHOWN=true
}

# Task 1: Check that services are running
check_services() {
	local service

	echo "=== Services Check ==="

	# not-found means a typo or another distro's name, not a stopped service.
	# The -- stops a name like -a being read as a systemctl option.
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

	# A folder that isn't a mount point is OK too: /boot is one on some installs
	for disk_mount_point_entered in $DISK_MOUNT_POINTS; do
		# Warn here, or df prints its own error and the cron log gets no WARNING
		if ! [ -d "$disk_mount_point_entered" ]; then
			if [ -e "$disk_mount_point_entered" ]; then
				report_warning "$disk_mount_point_entered is not a folder"
			else
				report_warning "$disk_mount_point_entered does not exist"
			fi
			continue
		fi

		# Not a pipe: read would run in a subshell and lose the variables
		read -r usage_percent real_mount_point < <(df --output=pcent,target "$disk_mount_point_entered" | tail -n +2)

		# realpath -s so /boot/ and //boot still match /boot
		if [ "$(realpath -s "$disk_mount_point_entered")" = "$real_mount_point" ]; then
			mount_display_name="$disk_mount_point_entered"
		else
			mount_display_name="$disk_mount_point_entered (on $real_mount_point)"
		fi

		usage=${usage_percent%\%}

		# Some mount points, like /proc, aren't real disks and df shows "-"
		if ! [[ "$usage" =~ ^[0-9]+$ ]]; then
			report_warning "$mount_display_name has no disk usage to check"
			continue
		fi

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

	# Users outside these groups only see their own logs, so errors could be hidden
	if [ "$EUID" -ne 0 ] && ! id -nG | grep -qwE "wheel|adm|systemd-journal"; then
		report_warning "Not run as root, errors from the system may be hidden"
	fi

	# If journalctl fails it prints nothing, which would look like "No
	# errors", so a failure is a WARNING instead.
	if ! journal_json=$(journalctl -p err -o json -b); then
		report_warning "Could not read the journal, errors were not checked"
		return
	fi

	# Count lines (json is one per entry). wc -l would give 1 for no errors.
	error_count=$(grep -c . <<< "$journal_json")

	if [ "$error_count" -eq 0 ]; then
		report_ok "No errors since last boot"
	else
		report_warning "Found $error_count errors since last boot"
		echo "The errors are:"
		journalctl -p err -b --no-pager
	fi
}

# Print the title, and the usage help unless run from cron or the menu
print_title_and_usage() {
	echo "Health Check on $(date)"
	echo

	if [ "$IS_CRONTAB" = false ] && [ "$MENU_SHOWN" = false ]; then
		show_usage
		echo
	fi
}

# Exit with 2 if any check printed a WARNING, 0 if everything was OK
exit_with_status_from_warnings() {
	if [ "$WARNING_FOUND" = true ]; then
		exit 2
	fi
	exit 0
}

# Read the settings, then run the checks
main() {
	parse_command_line_options "$@"
	validate_settings_or_exit
	run_menu_if_requested

	print_title_and_usage
	# After the title, so in a >> log each Command: line stays with its run
	print_equivalent_command_line "$MENU_SHOWN"
	check_services
	echo
	check_disk
	echo
	check_logs

	exit_with_status_from_warnings
}

main "$@"
