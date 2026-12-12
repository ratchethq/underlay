#!/bin/bash
# Builds the Hummingbird guest: the container image, then the disk the Mac
# app boots.
#
#   guest/hummingbird/build.sh [-t IMAGE] [-o disk.img] [-n] [-- BUILD ARGS]
#
#   -t IMAGE   the image's name (default localhost/underlay-hummingbird:latest).
#              Name it as the registry you will push it to
#              (ghcr.io/you/underlay-hummingbird:latest) and the guest's
#              `bootc upgrade` follows that registry from the first boot.
#   -o FILE    where the disk goes (default target/hummingbird/disk.img)
#   -n         image only, no disk
#   BUILD ARGS go to `podman build`: --build-arg OMARCHY=0, and so on
#              (the arguments are at the top of the Containerfile).
#
# Needs podman with root's storage, since the disk builder mounts
# filesystems: on a Mac, a machine made rootful
# (`podman machine init --rootful`, or `podman machine set --rootful`); on
# arm64 Linux, run this as root. The image is arm64 either way, and a Mac's
# podman machine builds it natively.
#
# Then, on the Mac, either put the disk in the app:
#
#   dist/bundle.sh -i target/hummingbird/disk.img
#
# or run it from the checkout (docs/building.md):
#
#   host/.build/release/Underlay --underlayd target/release/underlayd -- \
#       --disk target/hummingbird/disk.img --net gvproxy.sock
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
image=localhost/underlay-hummingbird:latest
out=$root/target/hummingbird/disk.img
disk=1
while getopts t:o:n o; do
    case $o in t) image=$OPTARG ;; o) out=$OPTARG ;; n) disk=0 ;; *) sed -n '2,29p' "$0" >&2; exit 2 ;; esac
done
shift $((OPTIND - 1))
builder=${IMAGE_BUILDER:-quay.io/centos-bootc/bootc-image-builder:latest}
base=${BASE:-quay.io/hummingbird-community/bootc-os:latest}

podman info --format '{{.Host.Security.Rootless}}' | grep -qx false ||
    { echo "build.sh: podman is rootless here; the disk builder needs root's storage (see the top of this file)" >&2; exit 1; }

# The builder no longer pulls: the base has to be in storage first.
podman pull --platform linux/arm64 "$base"
podman build --platform linux/arm64 --build-arg "BASE=$base" \
    -f "$root/guest/hummingbird/Containerfile" -t "$image" "$@" "$root"
echo "built $image"
[[ $disk == 1 ]] || exit 0

work=$(dirname "$out")/.disk-build
rm -rf "$work"
mkdir -p "$work"
# ext4, as Underlay's own images are; the root partition is grown into the
# machine's disk at boot by the base image's bootc-generic-growpart.
podman run --rm --privileged --pull=newer --platform linux/arm64 \
    --security-opt label=type:unconfined_t \
    -v "$work":/output \
    -v "$root/guest/hummingbird/files/disk.toml":/config.toml:ro \
    -v /var/lib/containers/storage:/var/lib/containers/storage \
    "$builder" --type raw --rootfs ext4 "$image"

raw=$(find "$work" -name '*.raw' | head -1)
[[ -n $raw ]] || { echo "build.sh: the disk builder left no .raw under $work" >&2; exit 1; }
mv "$raw" "$out"
rm -rf "$work"
echo "built $out"
