#!/system/bin/sh
operators_file=$log_dir/operators.conf
settings_file=$log_dir/settings.conf
radio_profile_dir=/dev/samsung-fixes-nr

find_resetprop() {
    command -v resetprop && return
    for candidate in /data/adb/ksu/bin/resetprop /data/adb/magisk/resetprop; do
        if [ -x "$candidate" ]; then printf '%s\n' "$candidate"; return; fi
    done
    return 1
}

setting() {
    case "$(awk -F= -v key="$1" '$1 == key && $2 ~ /^[01]$/ { value=$2 } END { print value }' "$settings_file" 2>/dev/null)" in
        0) echo 0 ;;
        *) echo 1 ;;
    esac
}

sim_snapshot() {
    printf '%s|%s|%s|%s\n' "$(getprop gsm.sim.state)" "$(getprop gsm.sim.operator.numeric)" \
        "$(getprop gsm.operator.numeric)" "$(getprop gsm.operator.isroaming)"
}

active_plmns() {
    printf '%s\n' "$1" | awk -F'|' -v include_roam="$2" '
        function add(plmn) {
            if (plmn ~ /^[0-9]+$/ && (length(plmn) == 5 || length(plmn) == 6) &&
                plmn != "00000" && plmn != "000000" && !seen[plmn]++)
                list = list (list ? "," : "") plmn
        }
        {
            n=split($1,state,","); split($2,home,",")
            split($3,visited,","); split($4,roam,",")
            for (i=1; i<=n; i++) if (state[i] == "LOADED") {
                add(home[i])
                if (include_roam && roam[i] == "true") add(visited[i])
            }
        }
        END { print list }' | tr ',' '\n' | sort -u | paste -sd, -
}

# an explicit rule takes precedence over automatic additions for that PLMN.
automatic_plmns() {
    if [ ! -r "$operators_file" ]; then
        printf '%s\n' "$1"
        return
    fi
    awk -v candidates="$1" '
        { sub(/#.*/, ""); if (NF == 2) manual[$1]=1 }
        END {
            n=split(candidates, plmn, ",")
            for (i=1; i<=n; i++) if (!(plmn[i] in manual))
                output=output (output ? "," : "") plmn[i]
            print output
        }' "$operators_file"
}

show_operator_rules() {
    [ -r "$operators_file" ] || return 0
    awk '{ sub(/#.*/, ""); if (NF == 2) print $1, $2 }' "$operators_file" |
        while read -r operator modes; do
            ui_print "- Adding $operator with $modes"
        done
}

relevant_change() {
    printf '%s\n%s\n' "$1" "$2" | awk -F'|' -v enabled="$sim_changes" -v roaming="$roaming_changes" '
        NR == 1 {
            n=split($1,oldstate,","); split($2,oldhome,",")
            split($3,oldvisited,","); split($4,oldroam,",")
        }
        NR == 2 {
            m=split($1,state,","); split($2,home,",")
            split($3,visited,","); split($4,roam,",")
            for (i=1; i<=n || i<=m; i++) {
                wasReady=oldstate[i]=="LOADED"; ready=state[i]=="LOADED"
                if (oldhome[i]!=home[i] &&
                    (oldhome[i]!="" && home[i]!="" || oldstate[i]=="ABSENT" || state[i]=="ABSENT"))
                    changed=1
                if (enabled && wasReady!=ready) changed=1
                if (roaming && wasReady && ready && oldhome[i]==home[i] &&
                    (oldroam[i]!=roam[i] || roam[i]=="true" && oldvisited[i]!=visited[i])) changed=1
            }
        }
        END { exit !changed }'
}

prepare_profile() {
    CLASSPATH="$module_dir/cp-profile.jar" app_process /system/bin RenderProfile \
        "$module_dir/factory-carrier-feature.json" "$module_dir" "$operators_file" "$1" "$2" \
        >>"$log_file" 2>&1
}

state_file=$log_dir/state.conf

state_value() {
    awk -v key="$1" 'index($0,key "=")==1 { print substr($0,length(key)+2); exit }' "$state_file" 2>/dev/null
}

config_fingerprint() {
    (sha256sum "$operators_file" "$settings_file" 2>/dev/null || true) | sha256sum | awk '{print $1}'
}

operators_fingerprint() {
    if [ -r "$operators_file" ]; then
        sha256sum < "$operators_file" | awk '{print $1}'
    else
        printf '%s\n' absent
    fi
}

file_hash() {
    [ -s "$1" ] || return 1
    sum=$(sha256sum < "$1") || return 1
    printf '%s\n' "${sum%% *}"
}

save_state() (
    umask 077
    pending=$(mktemp "$log_dir/.state.XXXXXX") || exit 1
    trap 'rm -f "$pending"' EXIT
    printf '%s\n' "id=$state_id" "model=$model" "bootloader=$bootloader" \
        "baseband=$baseband" "csc=$csc" "install_plmns=$install_plmns" \
        "release=$release" "original_hash=$original_hash" \
        "sim_state=$1" "config_hash=$2" "profile_hash=$3" \
        "automatic_plmns=$automatic" "operators_hash=$operators_hash" > "$pending" || exit 1
    # the older module must not overwrite state published by an update, or, as it is called, samsung anti-rollback
    [ "$4" = install ] || [ "$(state_value id)" = "$state_id" ] || exit 1
    mv -f "$pending" "$state_file"
)
