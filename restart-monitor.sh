#!/system/bin/sh
# module framework calls this after replacing the active module directory
# leave the ril profile staged for the next boot.
/system/bin/sh "${0%/*}/start-monitor.sh" </dev/null &
