#!/system/bin/sh

module_dir=$MODPATH
title=$(sed -n 's/^name=//p' "$MODPATH/module.prop")
version=$(sed -n 's/^version=//p' "$MODPATH/module.prop")
author=$(sed -n 's/^author=//p' "$MODPATH/module.prop")
title="$title v$version"
byline="by $author"
width=${#title}
[ "${#byline}" -le "$width" ] || width=${#byline}
border=$(printf '%*s' "$((width + 6))" '' | tr ' ' '*')
ui_print "$border"
for line in "$title" "$byline"; do
    padding=$((width + 4 - ${#line}))
    ui_print "$(printf '*%*s%s%*s*' "$((padding / 2))" '' "$line" "$((padding - padding / 2))" '')"
done
ui_print "$border"

. "$MODPATH/log.sh"
. "$MODPATH/sim-state.sh"
. "$MODPATH/baseline.sh"
open_log || abort "Cannot open $log_file"
model=$(getprop ro.product.model)
bootloader=$(getprop ro.boot.bootloader)
baseband=$(getprop gsm.version.baseband)
baseband=${baseband%%,*}
module_log "install model=$model bootloader=$bootloader baseband=$baseband"

listed() {
    grep -Fxq -- "$1" "$MODPATH/$2"
}
if ! listed "$model" device.txt || ! listed "$model $bootloader $baseband" firmware.txt; then
    yellow=$(printf '\033[1;33m')
    reset=$(printf '\033[0m')
    ui_print "${yellow}! Module has not been verified on $model with $bootloader / $baseband.${reset}"
    ui_print "${yellow}! Report problems in Issues and attach $log_file.${reset}"
    module_log "unverified device or firmware"
fi

original="$MODPATH/factory-carrier-feature.json"
install_failed() {
    module_log "installation failed: $*"
    rm -f "$original" "$MODPATH/next-profile" "$MODPATH/selected-profile" \
        "$MODPATH/state-id" "$MODPATH/factory-table-fallback"
    if [ -d "$MODPATH/generated" ]; then rm -rf "$MODPATH/generated"; fi
    ui_print "! Report problems in Issues and attach $log_file."
    abort "$*"
}

# select a real CSC before expanding the path
csc=$(getprop mdc.matched_code)
[ -n "$csc" ] || csc=$(getprop ro.boot.carrierid)
case "$csc" in
    ''|*[!A-Za-z0-9_]*)
        install_failed "Cannot determine CSC."
        ;;
esac
ui_print "Detected CSC: $csc"
release=$(awk -F= '
    $1=="version" { version=$2 }
    $1=="versionCode" { code=$2 }
    END { if (version=="" || code=="") exit 1; print version "/" code }
' "$MODPATH/module.prop") || install_failed "Cannot determine the module version."
installed="/data/adb/modules/${MODPATH##*/}"
same_release=false
if [ -s "$installed/state-id" ] && [ "$(cat "$installed/state-id")" = "$(state_value id)" ] &&
    [ "$release" = "$(state_value release)" ] &&
    [ "$model" = "$(state_value model)" ] &&
    [ "$bootloader" = "$(state_value bootloader)" ] &&
    [ "$baseband" = "$(state_value baseband)" ] &&
    [ "$csc" = "$(state_value csc)" ]; then
    same_release=true
fi

source="/optics/configs/carriers/single/$csc/conf/system/customer_carrier_feature.json"
factory_read_failed() {
    install_failed "Cannot read the factory carrier profile for $csc."
}
cached="$installed/factory-carrier-feature.json"
if "$same_release" && cached_hash=$(file_hash "$cached") &&
    [ "$cached_hash" = "$(state_value original_hash)" ]; then
    cp "$cached" "$original" 2>>"$log_file" || factory_read_failed
    ui_print "- Same version detected, only refreshing carrier profile."
    module_log "reinstall: reused factory file for $model / $baseband / $csc"
elif [ -r "$source" ]; then
    cp "$source" "$original" 2>>"$log_file" || factory_read_failed
else
    busybox=$(command -v busybox || true)
    if [ -z "$busybox" ]; then
        for candidate in /data/adb/ksu/bin/busybox /data/adb/magisk/busybox; do
            if [ -x "$candidate" ]; then busybox=$candidate; break; fi
        done
    fi
    if [ -z "$busybox" ] || ! unshare -m /system/bin/sh "$MODPATH/extract-optics.sh" \
        "$busybox" "$csc" "$original" >>"$log_file" 2>&1; then
        factory_read_failed
    fi
fi
[ -s "$original" ] || factory_read_failed
chmod 600 "$original" || factory_read_failed
original_hash=$(file_hash "$original") || factory_read_failed
module_log "factory profile ready for CSC $csc"

# fall back to extracted modem tables only when their source radio matches
matches_factory_table() {
    [ "$(head -n 1 "$MODPATH/factory-tables/$1.txt" 2>/dev/null)" = "# BASELINE $2 $model $baseband" ]
}
if matches_factory_table nsa NSA && matches_factory_table dss NSA-DSS &&
    matches_factory_table sa SA && matches_factory_table sa-dss SA-DSS; then
    touch "$MODPATH/factory-table-fallback" || install_failed "Cannot select the matching modem tables."
fi

selected=active
previous="$installed/selected-profile"
if [ -f "$previous" ] && [ "$(cat "$previous")" = baseline ]; then
    selected=baseline
fi
chmod 444 "$MODPATH/cp-profile.jar" || install_failed "Cannot prepare profile tools."
snapshot=
install_plmns=
automatic=
if [ -f "$MODPATH/update-sim.sh" ]; then
    snapshot=$(sim_snapshot)
    install_plmns=$(active_plmns "$snapshot" "$(setting ENRP_REBUILD_ON_ROAMING)")
    automatic=$(automatic_plmns "$install_plmns")
    detected=$(printf '%s' "${install_plmns:-none}" | sed 's/,/, /g')
    ui_print "Auto-detected PLMNs: $detected"
else
    ui_print "Auto-detected PLMNs: disabled"
fi
operators_hash=$(operators_fingerprint)
prepare_profile "$automatic" "$selected" || install_failed "Could not generate the initial carrier profile."

[ -r /vendor/lib64/libsemnativecarrierfeature.so ] ||
    install_failed "Samsung carrier feature library is missing."
find_resetprop >/dev/null || install_failed "resetprop is unavailable."
current=$(getprop mdc.vendor.nw_path)
if [ -n "$current" ] && [ "$current" != "$radio_profile_dir" ]; then
    install_failed "The ROM already uses a different carrier profile directory ($current)."
fi
CLASSPATH="$MODPATH/cp-profile.jar" /system/bin/timeout 10 app_process /system/bin ApplyCpProfile --check \
    >>"$log_file" 2>&1 || install_failed "Samsung Radio Bridge is not reachable."

save_baseline || install_failed "Could not save the factory backup."

state_id="$$-$(date +%s)"
printf '%s\n' "$state_id" > "$MODPATH/state-id" || install_failed "Cannot save the installation ID."
printf '%s\n' "$selected" > "$MODPATH/selected-profile" || install_failed "Cannot select the carrier profile."
save_state "$snapshot" "$(config_fingerprint)" "$(cat "$MODPATH/next-profile")" install ||
    install_failed "Cannot save installation state."
[ "$selected" != active ] || show_operator_rules
ui_print "- Optional settings: $settings_file"
ui_print "- Optional operator overrides: $operators_file"
if [ -f "$MODPATH/start-monitor.sh" ]; then
    if "$same_release" && [ "${KSU_HAS_HOT_INSTALL:-false}" = true ]; then
        export MODULE_HOT_INSTALL_REQUEST=true
        export MODULE_HOT_RUN_SCRIPT=restart-monitor.sh
        module_log "reinstall: listener restart requested after KernelSU activation"
    else
        module_log "selected profile $selected; callback registration deferred until boot"
    fi
else
    ui_print "- Only $operators_file supplies operator additions."
    ui_print "- Reinstall after changing operator rules."
    module_log "selected manual profile $selected; SIM discovery disabled"
fi
ui_print "- Reboot to apply the prepared carrier profile."
