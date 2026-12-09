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

expected=$(cat "$module_dir/next-profile" 2>/dev/null)
case "$expected" in
    ''|*[!0-9]*) module_log "restore: invalid factory hash"; exit 1 ;;
esac
if [ "$(getprop mdc.vendor.nw_path)" != "$radio_profile_dir" ] ||
    [ "$(getprop mdc.sys.enable_smff)" != true ] ||
    [ "$(cat "$radio_profile_dir/hash" 2>/dev/null)" != "$expected" ]; then
    module_log "restore: factory profile was not staged"
    exit 1
fi
applied=$(cat /data/vendor/secradio/ccfh 2>/dev/null)
if [ "$applied" != "$expected" ]; then
    CLASSPATH="$module_dir/cp-profile.jar" app_process /system/bin ApplyCpProfile >>"$log_file" ||
        { module_log "restore: Radio Bridge request failed"; exit 1; }
fi
for attempt in $(seq 1 30); do
    if [ "$(cat /data/vendor/secradio/ccfh 2>/dev/null)" = "$expected" ]; then
        module_log "restore: rild recorded factory profile $expected; removal scheduled"
        touch "$module_dir/remove"
        exit $?
    fi
    sleep 1
done
module_log "restore: factory hash $expected not confirmed; restore module retained"
exit 1
