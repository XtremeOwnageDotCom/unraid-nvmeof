#!/usr/bin/env bash
# Build release artifacts.
#
#   package.sh userland <version> <out-dir>
#       nvmeof-<version>-x86_64-1.txz : rc script, event hooks, GUI page,
#       nvmetcli + vendored configshell/pyparsing (pinned, hash-checked)
#
#   package.sh kmod <unraid-kernel-release> <module-tree> <out-dir>
#       nvmeof-kmod-<release>.tar.xz (+ .sha256) from build-module.sh output
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# Pinned inputs. Bump deliberately; hashes are checked on every build.
NVMETCLI_GIT="git://git.infradead.org/users/hch/nvmetcli.git"
NVMETCLI_REF="4e15b9fc0d5675580a400e3bf999a341c8e0e90d"
WHEELS=(
  "configshell-fb 2.0.3 d0b5fd1d06f26a863178dd283b1a37147fa190197d67e3da85dd0e051a8a7d28"
  "pyparsing 3.3.3 ece8c00a69cf01b45d0b1dedabb469c90d8caf996d4fda40f147627a122849a4"
)

fetch_wheel() {  # name version sha256 destdir
  local url
  url=$(curl -sSf "https://pypi.org/pypi/$1/$2/json" | python3 -I -c '
import json, sys
for u in json.load(sys.stdin)["urls"]:
    if u["packagetype"] == "bdist_wheel" and u["filename"].endswith("-py3-none-any.whl"):
        print(u["url"]); break')
  [[ -n $url ]] || { echo "no wheel for $1 $2" >&2; exit 1; }
  curl -sSfL -o "$4/w.whl" "$url"
  echo "$3  $4/w.whl" | sha256sum -c - >/dev/null
  (cd "$4" && python3 -I -m zipfile -e w.whl . && rm -rf w.whl ./*.dist-info)
}

userland() {
  local ver=$1 out; out=$(realpath -m "$2"); mkdir -p "$out"
  local tmp; tmp=$(mktemp -d); trap 'rm -rf "$tmp"' RETURN
  local stage=$tmp/stage lib=$tmp/stage/usr/local/lib/nvmeof

  cp -a "$ROOT/src" "$stage"
  mkdir -p "$lib/python"

  git clone -q "$NVMETCLI_GIT" "$tmp/nvmetcli"
  git -C "$tmp/nvmetcli" checkout -q "$NVMETCLI_REF"
  cp "$tmp/nvmetcli/nvmetcli" "$lib/nvmetcli"
  cp -r "$tmp/nvmetcli/nvmet" "$lib/python/nvmet"
  rm -f "$lib/python/nvmet/test_nvmet.py"
  cp "$tmp/nvmetcli/COPYING" "$lib/COPYING.nvmetcli"

  for w in "${WHEELS[@]}"; do fetch_wheel $w "$lib/python"; done
  find "$lib/python" -name '__pycache__' -prune -exec rm -rf {} +

  # installpkg extracts onto /: every directory entry (including ./) must be 0755
  find "$stage" -type d -exec chmod 0755 {} +
  find "$stage" -type f -exec chmod 0644 {} +
  chmod 0755 "$stage/etc/rc.d/rc.nvmeof" "$stage/usr/local/sbin/nvmetcli" \
             "$lib/nvmetcli" "$stage"/usr/local/emhttp/plugins/nvmeof/event/*
  sed -i "s/^\*\*NVMe over Fabrics\*\*$/**NVMe over Fabrics** ($ver)/" \
    "$stage/usr/local/emhttp/plugins/nvmeof/README.md"

  local pkg="$out/nvmeof-$ver-x86_64-1.txz"
  tar --owner=0 --group=0 --sort=name -C "$stage" -cJf "$pkg" .
  (cd "$out" && sha256sum "$(basename "$pkg")" > "$(basename "$pkg").sha256")
  echo "$pkg"
}

kmod() {
  local rel=$1 tree; tree=$(realpath "$2"); local out; out=$(realpath -m "$3"); mkdir -p "$out"
  [[ -f $tree/lib/modules/$rel/extra/nvmet-tcp.ko.xz ]] || { echo "no module for $rel in $tree" >&2; exit 1; }
  find "$tree/lib" -type d -exec chmod 0755 {} +
  chmod 0644 "$tree/lib/modules/$rel/extra/nvmet-tcp.ko.xz"
  local f="$out/nvmeof-kmod-$rel.tar.xz"
  tar --owner=0 --group=0 --sort=name -C "$tree" -cJf "$f" "lib/modules/$rel"
  (cd "$out" && sha256sum "$(basename "$f")" > "$(basename "$f").sha256")
  echo "$f"
}

case "${1:-}" in
  userland) shift; userland "$@" ;;
  kmod)     shift; kmod "$@" ;;
  *) echo "usage: $0 userland <version> <out> | kmod <release> <tree> <out>" >&2; exit 1 ;;
esac
