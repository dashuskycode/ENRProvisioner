#!/system/bin/sh
# persistent root-only diagnostics, shared
log_dir=/data/adb/enrp
log_file=$log_dir/module.log

open_log() {
    (umask 077; mkdir -p "$log_dir" && touch "$log_file") &&
        chmod 700 "$log_dir" && chmod 600 "$log_file"
}

module_log() {
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$log_file"
}
