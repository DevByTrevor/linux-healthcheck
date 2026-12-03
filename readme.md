This is my plan for assignment 1:
 
services
- check services are running
- add multiple services to a variable
- add ok or warning status beside service name.
    - ok would be running
    - warning would be not running
- command systemctl to check services. 
  - option to see if it is active is-active
 
disk
  - check disk usage for all disks
  - show the percentage of how full it is, show status Ok, warning if it exceeds the set percent
  - Set percent number with a variable and allow to run with option
  - use command "df"
  - maybe use "mount" command to see what disks are mounted.
 
logs
  - errors
  - maybe since last boot
  - using journalctl command
     - journalctl has a -b option (only since last boot)
        - can maybe use -p err  to display errors only
  - can pipe into wc -l   to count lines to know to display two different messages
 
Displaying:
Display all output when the command is run, but filtered and have headers for each
Example of an option, maybe to override the default variable: ./healthcheck.sh 50
Normal run would use defaults ./healthcheck.sh
 
Extra:
- Could maybe add green for ok and yellow for warnings to make it easier to see.

