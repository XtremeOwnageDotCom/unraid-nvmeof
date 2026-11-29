#!/usr/bin/env bash
# Pull Unraid's kernel config + patches out of a release, without booting it.
#
# Usage: fetch-unraid-meta.sh <unraid-release.zip | bzmodules | URL> <out-dir>
# Prints the kernel release (e.g. 6.18.33-Unraid); meta lands in <out-dir>/<release>/.
#
# Unraid mounts bzmodules (squashfs) at /usr, and /usr/src/linux-<release>
# carries the exact .config and patch set the stock kernel was built from.
set -euo pipefail
SRC=$1; OUT=$(realpath -m "$2"); mkdir -p "$OUT"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

if [[ $SRC == http*://* ]]; then
  curl -sSfL --retry 3 -o "$tmp/release" "$SRC"; SRC=$tmp/release
fi

if unzip -tq "$SRC" >/dev/null 2>&1; then
  unzip -q -o "$SRC" bzmodules bzmodules.sha256 -d "$tmp"
  echo "$(head -c 64 "$tmp/bzmodules.sha256")  $tmp/bzmodules" | sha256sum -c - >&2
  BZ=$tmp/bzmodules
else
  BZ=$SRC
fi

unsquashfs -q -n -d "$tmp/sq" "$BZ" 'src/linux-*' >/dev/null
dir=$(find "$tmp/sq/src" -mindepth 1 -maxdepth 1 -type d -name 'linux-*' | head -1)
[[ -n $dir && -f $dir/config ]] || { echo "no src/linux-*/config in $BZ" >&2; exit 1; }
rel=${dir##*/linux-}
rm -rf "${OUT:?}/$rel"; mkdir -p "$OUT/$rel"
cp "$dir"/config "$dir"/*.patch "$OUT/$rel/" 2>/dev/null || cp "$dir"/config "$OUT/$rel/"
[[ -d $dir/drivers ]] && cp -r "$dir/drivers" "$OUT/$rel/"
echo "$rel"
