#!/system/bin/sh
# run once after a subscription, service-state or configuration callback
set -eu
module_dir=${0%/*}
. "$module_dir/log.sh"
. "$module_dir/sim-state.sh"
mode=$1
state_id=$(cat "$module_dir/state-id")
[ "$(state_value id)" = "$state_id" ] || exit 0
selection=$(cat "$module_dir/selected-profile")
model=$(state_value model)
bootloader=$(state_value bootloader)
baseband=$(state_value baseband)
csc=$(state_value csc)
release=$(state_value release)
original_hash=$(state_value original_hash)
install_plmns=$(state_value install_plmns)
previous=$(state_value sim_state)
old_fingerprint=$(state_value config_hash)
fingerprint=$(config_fingerprint)
old_automatic=$(state_value automatic_plmns)
old_operators_hash=$(state_value operators_hash)
automatic=$old_automatic
operators_hash=$(operators_fingerprint)
current=$previous
if [ "$mode" = dynamic ]; then
    current=$(sim_snapshot)
fi
sim_changes=$(setting ENRP_REBUILD_ON_SIM_STATE_CHANGE)
roaming_changes=$(setting ENRP_REBUILD_ON_ROAMING)
if [ "$fingerprint" != "$old_fingerprint" ] ||
    { [ "$mode" = dynamic ] && relevant_change "$previous" "$current"; }; then
    plmns=$install_plmns
    [ "$mode" != dynamic ] || plmns=$(active_plmns "$current" "$roaming_changes")
    automatic=$(automatic_plmns "$plmns")
    if [ "$automatic" != "$old_automatic" ] || [ "$operators_hash" != "$old_operators_hash" ]; then
        prepare_profile "$automatic" "$selection"
    fi
fi
if [ "$current" != "$previous" ] || [ "$fingerprint" != "$old_fingerprint" ]; then
    save_state "$current" "$fingerprint" "$(cat "$module_dir/next-profile")" update
fi
