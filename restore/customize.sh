#!/system/bin/sh

module_dir=$MODPATH
. "$MODPATH/log.sh"
. "$MODPATH/sim-state.sh"
. "$MODPATH/baseline.sh"
open_log || abort "Cannot open $log_file"

restore_failed() {
    module_log "restore install failed: $*"
    abort "$* See $log_file."
}

model=$(getprop ro.product.model)
baseband=$(getprop gsm.version.baseband)
baseband=${baseband%%,*}
csc=$(getprop mdc.matched_code)
[ -n "$csc" ] || csc=$(getprop ro.boot.carrierid)
backup=$(baseline_path) || restore_failed "Cannot identify model, baseband and CSC."
check_baseline "$backup" >>"$log_file" 2>&1 || restore_failed "No valid factory backup for $model / $baseband / $csc."

[ -r /vendor/lib64/libsemnativecarrierfeature.so ] || restore_failed "Samsung carrier feature library is missing."
find_resetprop >/dev/null || restore_failed "resetprop is unavailable."
current=$(getprop mdc.vendor.nw_path)
if [ -n "$current" ] && [ "$current" != "$radio_profile_dir" ]; then
    restore_failed "The ROM already uses another carrier profile directory ($current)."
fi
chmod 444 "$MODPATH/cp-profile.jar" || restore_failed "Cannot prepare profile tools."
CLASSPATH="$MODPATH/cp-profile.jar" /system/bin/timeout 10 app_process /system/bin ApplyCpProfile --check \
    >>"$log_file" 2>&1 || restore_failed "Samsung Radio Bridge is not reachable."

hash=$(cat "$backup/hash")
generation="$MODPATH/generated/$hash"
mkdir -p "$generation" && cp "$backup/customer_carrier_feature.json" "$generation/" &&
    printf '%s\n' "$hash" > "$MODPATH/next-profile" || restore_failed "Cannot stage the factory backup."
# also support replacing the normal installed package with this restore variant
if [ -s "$state_file" ]; then
    state_value id > "$MODPATH/state-id"
fi
ui_print "- Factory profile prepared. Reboot to apply it."
module_log "restore: prepared backup hash $hash"
