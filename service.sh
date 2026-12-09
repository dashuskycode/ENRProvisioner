#!/system/bin/sh

module_dir=${0%/*}
. "$module_dir/log.sh"
. "$module_dir/sim-state.sh"
open_log || exit 0
exec 2>>"$log_file"
for attempt in $(seq 1 120); do
    [ "$(getprop sys.boot_completed)" = 1 ] && break
    sleep 2
done
[ "$(getprop sys.boot_completed)" = 1 ] || exit 0
[ ! -e "$module_dir/disable" ] && [ ! -e "$module_dir/remove" ] || exit 0

# ccfh survives reboot even if the modem has not loaded the profile for this boot
if [ "$(getprop mdc.vendor.nw_path)" = "$radio_profile_dir" ] &&
    [ "$(getprop mdc.sys.enable_smff)" = true ] && [ -s "$radio_profile_dir/hash" ]; then
    expected=$(cat "$radio_profile_dir/hash")
    if CLASSPATH="$module_dir/cp-profile.jar" app_process /system/bin ApplyCpProfile >>"$log_file"; then
        module_log "radio: profile request queued (expected hash $expected)"
    else
        module_log "radio: profile request failed (expected hash $expected)"
    fi
fi

[ -f "$module_dir/start-monitor.sh" ] || exit 0
exec /system/bin/sh "$module_dir/start-monitor.sh"
