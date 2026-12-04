#!/bin/bash
#
# healthcheck.sh - Linux health check
#
# This script performs three administrative tasks:
#  1. Checks services are running or not
#  2. Checks disks to make sure they are below threshold
#  3. Checks logs for errors since last boot
#
#  Usage: sudo ./healthcheck.sh
#
#  Author: Trevor
#  Course: Linux Administration
#  Assignment: 1

# Add services you want to check are running
# Each service is seperated by a space, tab or newline
SERVICES="crond sshd"

# Add disk threshold number up to what is ok for the disk usage percent
# First value after script is threshold, if empty use default 50
DISK_THRESHOLD=${1:-50}

show_usage() {
        echo "Usage: sudo $0 [threshold]"
        echo "  threshold       disk usage warning level in percent (default: 50)"
}

# Validate disk threshold is only digits
if ! [[ "$DISK_THRESHOLD" =~ ^[0-9]+$ ]]; then
	show_usage
	exit 1
fi	

check_services() {
	echo "=== Services Check ==="

	# Check each set service and report if it's running or not.
	#   - Testing: 
	#     "sudo systemctl stop crond" then run script. 
	#     "sudo systemctl stop crond" then run script.
	for service in $SERVICES; do
		if systemctl is-active --quiet "$service"; then
			echo "OK	$service is running"
		else
			echo "WARNING	$service is not running"
		fi
	done

}

check_disk() {
	echo "=== Disk Check ==="

	df --output=pcent,target / /home /boot | tail -n +2 |
	while read -r usage_percent mount_point; do
		usage=${usage_percent%\%}
		if [ "$usage" -gt "$DISK_THRESHOLD" ]; then
			echo "WARNING	$mount_point is at $usage_percent"
		else
			echo "OK	$mount_point is at $usage_percent"
		fi
	done
}

check_logs() {
	echo "=== Log Check ==="

	error_count=$(journalctl -p err -o json -b | wc -l)

	if [ "$error_count" -eq 0 ]; then
		echo "OK	No errors since last boot"
	else
		echo "WARNING	Found $error_count errors since last boot"
		echo "The errors are:"
		journalctl -p err -b
	fi
}

echo "Health Check on $(date)"
echo
check_services
echo
check_disk
echo
check_logs

