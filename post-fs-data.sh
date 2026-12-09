#!/system/bin/sh
# next-profile selects the complete profile generation to stage for this boot
# copy its encoded carrier file into /dev before rild starts.
set -eu
module=${0%/*}
. "$module/log.sh"
. "$module/sim-state.sh"
open_log || exit 0
exec 2>>"$log_file"
[ -r /vendor/lib64/libsemnativecarrierfeature.so ] || exit 0
if [ ! -f "$module/next-profile" ]; then
    module_log "boot: no generated profile selected"
    exit 0
fi
hash=$(cat "$module/next-profile")
case "$hash" in ''|*[!0-9]*) exit 1 ;; esac
generated="$module/generated/$hash/customer_carrier_feature.json"
path=$radio_profile_dir
current=$(getprop mdc.vendor.nw_path)
if [ -n "$current" ] && [ "$current" != "$path" ]; then
    module_log "boot: existing Samsung carrier directory left active"
    exit 0
fi
resetprop=$(find_resetprop || true)
if [ -z "$resetprop" ]; then
    module_log "boot: resetprop unavailable"
    exit 0
fi
mkdir -p "$path"
chmod 755 "$path"
cp "$generated" "$path/profile.tmp"
chmod 644 "$path/profile.tmp"
chcon u:object_r:vendor_configs_file:s0 "$path" "$path/profile.tmp"
mv "$path/profile.tmp" "$path/customer_carrier_feature.json"
"$resetprop" -n mdc.vendor.nw_path "$path"
# rild reads this switch at startup to enable the samsung carrier feature loader
"$resetprop" -n mdc.sys.enable_smff true
printf '%s\n' "$hash" > "$path/hash"
module_log "boot: staged carrier profile $hash"
