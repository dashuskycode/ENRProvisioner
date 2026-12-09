#!/system/bin/sh

module_dir=${0%/*}
. "$module_dir/log.sh"
. "$module_dir/sim-state.sh"
[ -f "$module_dir/update-sim.sh" ] && [ -s "$module_dir/state-id" ] &&
    [ -f "$module_dir/selected-profile" ] || exit 0
[ ! -e "$module_dir/disable" ] && [ ! -e "$module_dir/remove" ] || exit 0
[ "$(state_value id)" = "$(cat "$module_dir/state-id")" ] || exit 0

export CLASSPATH="$module_dir/cp-profile.jar"
exec app_process /system/bin SimMonitor "$module_dir" "$log_dir" >>"$log_file" 2>&1
