#!/system/bin/sh
# Called in a private mount namespace when /optics is not mounted.
set -eu
busybox=$1
csc=$2
output=$3
"$busybox" mount --make-rprivate /
dir=$(mktemp -d /dev/exynos-optics.XXXXXX)
mounted=false
cleanup() {
    if "$mounted"; then umount "$dir" || return; fi
    rmdir "$dir"
}
trap cleanup EXIT
# noload keeps ext4 from replaying the journal on a read-only mount.
mount -t ext4 -o ro,noload,nosuid,nodev,noexec /dev/block/by-name/optics "$dir"
mounted=true
cp "$dir/configs/carriers/single/$csc/conf/system/customer_carrier_feature.json" "$output"
