#!/system/bin/sh

baseline_path() {
    # use a separate backup for each model, modem rev and csc
    for part in "$model" "$baseband" "$csc"; do
        case "$part" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
    done
    printf '%s\n' "$log_dir/baseline/$model/$baseband/$csc"
}

check_baseline() (
    cd "$1" || exit 1
    hash=$(cat hash) || exit 1
    case "$hash" in ''|*[!0-9]*) exit 1 ;; esac
    [ -s customer_carrier_feature.json ] && sha256sum -c sha256
)

reuse_baseline() {
    check_baseline "$1" >>"$log_file" 2>&1 || return 1
    ui_print "- Found existing backup"
    module_log "factory backup retained at $1"
}

save_baseline() (
    umask 077
    backup=$(baseline_path) || exit 1
    if [ -e "$backup" ] || [ -L "$backup" ]; then
        reuse_baseline "$backup"
        exit $?
    fi
    parent=${backup%/*}
    mkdir -p "$parent" || exit 1
    work=$(mktemp -d "$parent/.baseline.XXXXXX") || exit 1
    trap 'rm -rf -- "$work"' EXIT
    mkdir "$work/reserve" "$work/backup" || exit 1
    # reserve every factory list available for modem
    CLASSPATH="$module_dir/cp-profile.jar" app_process /system/bin RenderProfile \
        "$module_dir/factory-carrier-feature.json" "$module_dir" "$work/no-overrides" "" \
        reserve "$work/reserve" >>"$log_file" 2>&1 || exit 1
    hash=$(cat "$work/reserve/next-profile") || exit 1
    cp "$work/reserve/generated/$hash/customer_carrier_feature.json" "$work/backup/" || exit 1
    printf '%s\n' "$hash" > "$work/backup/hash" || exit 1
    (cd "$work/backup" && sha256sum hash customer_carrier_feature.json > sha256) || exit 1
    if /system/bin/mv -nT "$work/backup" "$backup" && [ ! -d "$work/backup" ]; then
        module_log "factory backup saved at $backup"
    else
        reuse_baseline "$backup"
    fi
)
