#!/system/bin/sh

module_dir=${0%/*}
. "$module_dir/log.sh"
. "$module_dir/sim-state.sh"
open_log || exit 0

if [ -s "$module_dir/state-id" ] && [ "$(state_value id)" = "$(cat "$module_dir/state-id")" ]; then
    rm -f "$state_file" || module_log "uninstall: could not remove runtime state"
fi
module_log "uninstall: factory backup and configuration retained"
