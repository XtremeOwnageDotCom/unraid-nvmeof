#!/usr/bin/env bash
# Build nvmet-tcp.ko for one Unraid kernel.
#
# Usage: build-module.sh <unraid-kernel-release> <meta-dir> <out-dir>
#   unraid-kernel-release  e.g. 6.18.33-Unraid  (uname -r on the Unraid box)
#   meta-dir               copy of /usr/src/linux-<release> from that Unraid
#                          release (config + *.patch + drivers/md/*)
#   out-dir                where the package tree is written
#
# Unraid builds NVMe target core in (CONFIG_NVME_TARGET=y) but leaves the TCP
# transport off. With CONFIG_MODULE_SIG and CONFIG_MODVERSIONS both unset, a
# module from the same source + config only has to match vermagic to load.
# TLS stays off: CONFIG_NVME_TARGET_TCP_TLS changes struct layout in nvmet.h,
# and Unraid's built-in core was compiled without it.
set -euo pipefail

REL="$1"; META="$(realpath "$2")"; OUT="$(realpath -m "$3")"
KVER="${REL%%-*}"                      # 6.18.33
MAJOR="${KVER%%.*}"                    # 6
WORK="${WORK:-$(mktemp -d)}"
JOBS="${JOBS:-$(nproc)}"

[[ -f "$META/config" ]] || { echo "no config in $META" >&2; exit 1; }

want_cc=$(sed -n 's/^CONFIG_CC_VERSION_TEXT="\(.*\)"$/\1/p' "$META/config")
have_cc=$(gcc --version | head -1)
[[ "$have_cc" == "$want_cc" ]] || echo "warn: Unraid built with '$want_cc', building with '$have_cc'" >&2

mkdir -p "$WORK"
cd "$WORK"
if [[ ! -d "linux-$KVER" ]]; then
  base="https://cdn.kernel.org/pub/linux/kernel/v${MAJOR}.x"
  [[ -f "linux-$KVER.tar.xz" ]] || curl -sSfL --retry 3 -O "$base/linux-$KVER.tar.xz"
  curl -sSfL --retry 3 -o sha256sums.asc "$base/sha256sums.asc"
  grep " linux-$KVER.tar.xz\$" sha256sums.asc | sha256sum -c -
  tar xf "linux-$KVER.tar.xz"
fi
cd "linux-$KVER"

for p in "$META"/*.patch; do
  [[ -e "$p" ]] || continue
  patch -p1 -s -N --dry-run < "$p" >/dev/null && patch -p1 -s -N < "$p" \
    || echo "warn: $(basename "$p") did not apply (already applied?)" >&2
done
[[ -d "$META/drivers" ]] && cp -r "$META/drivers/." drivers/

cp "$META/config" .config
./scripts/config --module NVME_TARGET_TCP --disable NVME_TARGET_TCP_TLS
make -s olddefconfig

# Refuse to build if anything but toolchain version strings moved.
drift=$(diff <(grep -v '^#' "$META/config" | sort) <(grep -v '^#' .config | sort) \
  | grep -E '^[<>] CONFIG_' \
  | grep -vE 'CONFIG_(CC_VERSION_TEXT|GCC_VERSION|AS_VERSION|LD_VERSION|PAHOLE_VERSION|RUSTC_[A-Z_]+|NVME_TARGET_TCP)=' || true)
if [[ -n "$drift" ]]; then
  echo "config drift vs Unraid's config, refusing to build:" >&2
  echo "$drift" >&2
  exit 1
fi

# vmlinux gives modpost the export table of the built-in nvmet core;
# modules_prepare provides scripts/module.lds for the final link.
make -s -j"$JOBS" vmlinux
make -s -j"$JOBS" modules_prepare
cp vmlinux.symvers Module.symvers
make -s -j"$JOBS" M=drivers/nvme/target modules

ko=drivers/nvme/target/nvmet-tcp.ko
got=$(modinfo -F vermagic "$ko")
want="$REL SMP preempt mod_unload "
[[ "$got" == "$want" ]] || { echo "vermagic mismatch: '$got' != '$want'" >&2; exit 1; }

dest="$OUT/lib/modules/$REL/extra"
mkdir -p "$dest"
xz -c --check=crc32 "$ko" > "$dest/nvmet-tcp.ko.xz"
echo "built $dest/nvmet-tcp.ko.xz ($got)"
