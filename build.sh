#!/bin/sh
set -eu
[ "$#" -eq 0 ] || { echo "Usage: $0" >&2; exit 1; }
no_autodiscovery=${ENRP_NO_AUTODISCOVERY:-0}
case "$no_autodiscovery" in
    0|1) ;;
    *) echo 'ENRP_NO_AUTODISCOVERY must be 0 or 1.' >&2; exit 1 ;;
esac
mod=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
sdk=${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}
api=${ANDROID_JAR:-"${sdk:+$sdk/platforms/android-35/android.jar}"}
jdk=${JAVA_HOME:+$JAVA_HOME/bin/}
[ -r "$api" ] || { echo 'Set ANDROID_SDK_ROOT or ANDROID_JAR for API 35.' >&2; exit 1; }
if [ -n "${R8_JAR:-}" ]; then
    set -- "${jdk}java" -cp "$R8_JAR" com.android.tools.r8.D8
else
    set -- "${D8:-${sdk:+$sdk/build-tools/35.0.0/d8}}"
    [ -n "$1" ] || { echo 'Set D8 or R8_JAR, or install Android build-tools 35.0.0.' >&2; exit 1; }
fi

out=$(mktemp -d)
trap 'rm -rf -- "$out"' EXIT
package="$out/normal"
restore="$out/restore"
mkdir -p "$out/classes" "$package" "$restore"
omc=${OMC_DECODER_JAR:-"$out/omc-decoder.jar"}
if [ -z "${OMC_DECODER_JAR:-}" ]; then
    curl -fsSL 'https://github.com/fei-ke/OmcTextDecoder/releases/download/v0.3/omc-decoder.jar' -o "$omc"
fi
printf '%s  %s\n' 60e4924576bd0b101d1a49d8fdca2802d5cf070431abf4e583745adf305c3a7e "$omc" | sha256sum -c -
unzip -jq "$omc" 'OmcTextDecoder*.class' -d "$out/classes"
unzip -p "$omc" META-INF/LICENSE.txt > "$package/OMC-DECODER-LICENSE.txt"
printf '%s\n' 'OmcTextDecoder v0.3 by fei-ke (Apache-2.0)' \
    'https://github.com/fei-ke/OmcTextDecoder/tree/v0.3' > "$package/OMC-DECODER-SOURCE.txt"
"${jdk}javac" --release 8 -Xlint:-options -classpath "$api:$omc" -d "$out/classes" \
    "$mod/ApplyCpProfile.java" "$mod/RenderProfile.java" "$mod/CarrierLists.java" "$mod/ProfileHash.java"
if [ "$no_autodiscovery" = 0 ]; then
    "${jdk}javac" --release 8 -Xlint:-options -classpath "$api" -d "$out/classes" "$mod/SimMonitor.java"
    cp "$mod/start-monitor.sh" "$mod/restart-monitor.sh" "$mod/update-sim.sh" "$package/"
fi

factory=${FACTORY_PROFILE_DIR:-"$mod/profiles/baseline"}
mkdir "$package/factory-tables"
cp "$factory/nsa.txt" "$factory/dss.txt" "$factory/sa.txt" "$factory/sa-dss.txt" "$package/factory-tables/"
for f in customize.sh extract-optics.sh operators.conf.example settings.conf.example LLVM-LICENSE.txt device.txt firmware.txt service.sh; do
    cp "$mod/$f" "$package/" 
done
"$@" --min-api 30 --lib "$api" --output "$package/cp-profile.jar" "$out/classes/"*.class
"$@" --min-api 30 --lib "$api" --output "$restore/cp-profile.jar" "$out/classes/ApplyCpProfile.class"
cp "$mod/restore/customize.sh" "$mod/restore/service.sh" "$restore/"
for f in LICENSE.txt module.prop log.sh sim-state.sh baseline.sh post-fs-data.sh uninstall.sh skip_mount; do
    cp "$mod/$f" "$package/"
    cp "$mod/$f" "$restore/"
done

version=$(sed -n 's/^version=//p' "$mod/module.prop")
normal_zip="ENRProvisioner-$version.zip"
restore_zip=ENRProvisioner_restore.zip
(cd "$package" && zip -qr "$out/$normal_zip" ./*)
(cd "$restore" && zip -qr "$out/$restore_zip" ./*)
unzip -tq "$out/$normal_zip"
unzip -tq "$out/$restore_zip"
mkdir -p "$mod/dist"
mv "$out/$normal_zip" "$out/$restore_zip" "$mod/dist/"
printf '%s\n' "$mod/dist/$normal_zip" "$mod/dist/$restore_zip"
