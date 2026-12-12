#!/bin/bash
# Builds Underlay's kernel changes as out-of-tree modules for the kernel a
# Hummingbird image already has, so the image keeps Fedora's own kernel
# (ARK) and only two modules differ:
#
#   underlay_power.ko   the Mac's battery and mains (guest/kernel/0103)
#   virtio-gpu.ko       Fedora's driver with Underlay's virtio-gpu patches
#                       (guest/kernel/0101, 0102, 0104, 0105, or their
#                       rebase in series-X.Y here); installed under
#                       updates/, which depmod prefers to the kernel's own
#
#   build-kmods.sh prepare KVER WORK    fetch and patch the sources
#   build-kmods.sh build   KVER WORK OUT  compile against kernel-devel
#
# KVER is a kernel release as in /usr/lib/modules (uname -r). prepare needs
# curl, tar, patch and awk and no kernel headers, so it can be checked on
# any machine. build needs /usr/src/kernels/KVER (kernel-devel).
#
# KMOD_VIRTIO_GPU=0 leaves Fedora's virtio-gpu alone and builds only
# underlay_power.
#
# Where the virtio-gpu sources come from, in order:
#   KERNEL_SRC_DIR   a kernel tree already on disk
#   KERNEL_SRC_URL   a tarball of one
#   otherwise        worked out from KVER: an ARK snapshot names its mainline
#                    commit (…gitSHA…), a release its tag
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
patches=${UNDERLAY_KERNEL_PATCHES:-$here/../../kernel}

die() { echo "build-kmods: $*" >&2; exit 1; }

# kver_url KVER: the tarball that holds this kernel's sources.
#   7.4.0-0.rc3.20261201git0123abcd4567.31.fc46.aarch64  mainline commit
#   7.4.0-0.rc3.31.fc46.aarch64                          v7.4-rc3
#   7.4.0-63.fc46.aarch64                                v7.4
#   7.3.8-200.fc45.aarch64                               v7.3.8 (stable)
kver_url() {
    local kver=$1 base=${1%%-*} rel=${1#*-} x y z
    IFS=. read -r x y z <<<"$base"
    if [[ $rel =~ git([0-9a-f]{7,40}) ]]; then
        echo "https://github.com/torvalds/linux/archive/${BASH_REMATCH[1]}.tar.gz"
    elif [[ $rel =~ ^0\.rc([0-9]+)\. ]]; then
        echo "https://github.com/torvalds/linux/archive/refs/tags/v$x.$y-rc${BASH_REMATCH[1]}.tar.gz"
    elif [[ ${z:-0} == 0 ]]; then
        echo "https://github.com/torvalds/linux/archive/refs/tags/v$x.$y.tar.gz"
    else
        echo "https://github.com/gregkh/linux/archive/refs/tags/v$x.$y.$z.tar.gz"
    fi
}

# gpu_series KVER: the directory of virtio-gpu patches for this kernel: the
# series-X.Y here with the highest version not above the kernel's, or the
# originals in guest/kernel (written for 7.3) for anything older.
gpu_series() {
    local base=${1%%-*} x y d v best="" bx=0 by=0
    IFS=. read -r x y _ <<<"$base"
    for d in "$here"/series-*/; do
        [[ -d $d ]] || continue
        v=${d%/}; v=${v##*series-}
        local sx=${v%%.*} sy=${v#*.}
        (( sx < x || (sx == x && sy <= y) )) || continue
        (( sx > bx || (sx == bx && sy >= by) )) && { best=${d%/}; bx=$sx; by=$sy; }
    done
    echo "${best:-$patches}"
}

prepare() {
    local kver=$1 work=$2 gpu power url p series
    gpu=$work/virtio-gpu power=$work/underlay_power
    rm -rf "$gpu" "$power"
    mkdir -p "$gpu" "$power"

    # underlay_power: one new file, carried in the patch that adds it.
    awk '/^\+\+\+ b\/drivers\/power\/supply\/underlay_power\.c/ { on = 1; next }
         on && /^(diff |--- |-- $)/ { on = 0 }
         on && /^@@/ { next }
         on && /^\+/ { print substr($0, 2) }' \
        "$patches"/0103-*.patch > "$power/underlay_power.c"
    grep -q MODULE_LICENSE "$power/underlay_power.c" || die "underlay_power.c did not come out of 0103"
    echo 'obj-m += underlay_power.o' > "$power/Kbuild"

    [[ ${KMOD_VIRTIO_GPU:-1} == 1 ]] || { rmdir "$gpu"; return 0; }

    # virtio-gpu: the kernel's own directory, then our patches.
    if [[ -n ${KERNEL_SRC_DIR:-} ]]; then
        cp -r "$KERNEL_SRC_DIR/drivers/gpu/drm/virtio/." "$gpu/"
    else
        url=${KERNEL_SRC_URL:-$(kver_url "$kver")}
        echo "build-kmods: virtio-gpu sources from $url"
        # The whole tree streams past; only this directory is kept.
        curl -fsSL --retry 3 "$url" |
            tar -xzf - -C "$gpu" --strip-components=5 --wildcards '*/drivers/gpu/drm/virtio/*' ||
            die "no kernel sources at $url (set KERNEL_SRC_URL or KERNEL_SRC_DIR)"
    fi
    [[ -f $gpu/virtgpu_drv.c ]] || die "no virtio-gpu sources found"

    series=$(gpu_series "$kver")
    echo "build-kmods: virtio-gpu patches from ${series#"$here"/}"
    for p in "$series"/01*-drm-virtio-*.patch; do
        # -p5: the patches name files as a/drivers/gpu/drm/virtio/FILE.
        # No fuzz: a patch that only nearly fits is rebased, not guessed at.
        patch -d "$gpu" -p5 --no-backup-if-mismatch -F0 < "$p" ||
            die "$(basename "$p") does not apply to kernel $kver; rebase it into a new series-X.Y, or build with KMOD_VIRTIO_GPU=0"
    done

    # In the tree the trace header is found through a path relative to
    # include/trace; out of it, through -I of this directory.
    sed -i 's|^#define TRACE_INCLUDE_PATH .*|#define TRACE_INCLUDE_PATH .|' "$gpu/virtgpu_trace.h"
    grep -q '^#define TRACE_INCLUDE_PATH \.$' "$gpu/virtgpu_trace.h" || die "virtgpu_trace.h has no TRACE_INCLUDE_PATH"
    # $(src), as written: Kbuild expands it.
    # shellcheck disable=SC2016
    printf '\nccflags-y += -I$(src)\n' >> "$gpu/Makefile"
    # A kernel built without the driver would make the Makefile build nothing.
    # shellcheck disable=SC2016
    sed -i 's|^obj-\$(CONFIG_DRM_VIRTIO_GPU)|obj-m|' "$gpu/Makefile"
    grep -q '^obj-m' "$gpu/Makefile" || die "virtio-gpu's Makefile is not the shape expected"
}

build() {
    local kver=$1 work=$2 out=$3 kdir=/usr/src/kernels/$1 dest d
    [[ -d $kdir ]] || die "no kernel headers at $kdir (install kernel-devel for $kver)"
    dest=$out/usr/lib/modules/$kver/updates
    mkdir -p "$dest"
    for d in underlay_power virtio-gpu; do
        [[ -d $work/$d ]] || continue
        make -C "$kdir" M="$work/$d" -j"$(nproc)" modules
        install -m644 "$work/$d"/*.ko "$dest/"
    done
    ls -l "$dest"
}

case ${1:-} in
    prepare) [[ $# == 3 ]] || die "prepare KVER WORK"; prepare "$2" "$3" ;;
    build)   [[ $# == 4 ]] || die "build KVER WORK OUT"; build "$2" "$3" "$4" ;;
    url)     kver_url "$2" ;;
    series)  gpu_series "$2" ;;
    *)       sed -n '2,25p' "$0" >&2; exit 2 ;;
esac
