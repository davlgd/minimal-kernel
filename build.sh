#!/usr/bin/env bash
# Build the kernel: ./build.sh [version]   (default: the latest stable of kernel.org)
#
#   ./build.sh --latest    print that version and stop
#   ./build.sh --config    stop once the configuration is made and checked
#
# Result in out/: minimal-kernel-<version>-<revision>-x86_64.tar.zst, its .config, the sources
# it was made from and SHA256SUMS. REVISION counts the builds of one version (default: 1).
set -euo pipefail
umask 022
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=${WORK:-$HERE/work}; OUT=${OUT:-$HERE/out}; JOBS=${JOBS:-$(nproc)}
REVISION=${REVISION:-1}
# The two people who sign kernel.org releases: Linus Torvalds and Greg Kroah-Hartman.
SIGNERS="ABAF11C65A2970B130ABE3C479BE3E4300411886 647F28654894E3BD457199BE38DBBDC86092693E"

# "stable" and not "mainline": a new series is picked up with its first corrected release.
latest() {
  curl -fsSL --retry 3 https://www.kernel.org/releases.json | python3 -c '
import json, sys
v = [r["version"] for r in json.load(sys.stdin)["releases"] if r["moniker"] == "stable" and not r["iseol"]]
print(max(v, key=lambda s: [int(n) for n in s.split(".")]))'
}

fetch() { # version -> $SRC, signature checked
  local v=$1 url=https://cdn.kernel.org/pub/linux/kernel/v${1%%.*}.x
  SRC=$WORK/linux-$v
  [ -e "$SRC/.verified" ] && return
  rm -rf "$SRC"; mkdir -p "$WORK"; cd "$WORK"
  curl -fsSL --retry 3 -O "$url/linux-$v.tar.xz" -O "$url/linux-$v.tar.sign"
  export GNUPGHOME=$WORK/gnupg; rm -rf "$GNUPGHOME"; mkdir -m 700 "$GNUPGHOME"
  gpg --batch --quiet --auto-key-locate clear,wkd --locate-external-keys torvalds@kernel.org gregkh@kernel.org >/dev/null
  local status signer
  status=$(xz -dc "linux-$v.tar.xz" | gpg --batch --status-fd 1 --verify "linux-$v.tar.sign" - 2>/dev/null) || { echo "bad signature: linux-$v" >&2; exit 1; }
  # GOODSIG first: gpg also prints VALIDSIG for a revoked key
  signer=$(awk '$2 == "GOODSIG" { good = 1 } $2 == "VALIDSIG" && good { print $NF }' <<<"$status")
  [[ -n $signer && " $SIGNERS " == *" $signer "* ]] || { echo "signed by an unexpected key: ${signer:-none}" >&2; exit 1; }
  echo "linux-$v: good signature from $signer"
  tar -xf "linux-$v.tar.xz"; touch "$SRC/.verified"
}

configure() {
  cd "$SRC"
  KCONFIG_ALLCONFIG=$HERE/kernel.config make -s alldefconfig
  scripts/config --set-str LOCALVERSION "-$REVISION-minimal" --disable LOCALVERSION_AUTO
  make -s olddefconfig
  local line name missing=0
  while IFS= read -r line; do
    case $line in
      CONFIG_*=*) grep -qxF -- "$line" .config && continue; name=${line%%=*} ;;
      '# CONFIG_'*' is not set') name=${line#\# }; name=${name%% *}; grep -q "^$name=" .config || continue ;;
      *) continue ;;
    esac
    echo "not honoured: $line   (got: $(grep -E "^(# )?$name[ =]" .config || echo 'no such option'))" >&2; missing=1
  done < "$HERE/kernel.config"
  [ "$missing" = 0 ] || exit 1
  echo "configuration: $(grep -c '=y$' .config) built in, $(grep -c '=m$' .config) modules"
}

compile() {
  cd "$SRC"
  export KBUILD_BUILD_USER=minimal-kernel KBUILD_BUILD_HOST=localhost
  KBUILD_BUILD_TIMESTAMP=$(LC_ALL=C date -u -d "@$(stat -c %Y Makefile)"); export KBUILD_BUILD_TIMESTAMP
  make -j"$JOBS" bzImage modules
  local release tree dir; release=$(make -s kernelrelease); tree=$WORK/tree; dir=$tree/usr/lib/modules/$release
  rm -rf "$tree"; mkdir -p "$tree/usr"
  make -s INSTALL_MOD_PATH="$tree/usr" INSTALL_MOD_STRIP=1 modules_install
  rm -f "$dir/build" "$dir/source"
  install -m 644 "$(make -s image_name)" "$dir/vmlinuz"
  install -m 644 .config "$dir/config"
  install -Dm 644 -t "$tree/usr/share/licenses/minimal-kernel" COPYING LICENSES/preferred/GPL-2.0 LICENSES/exceptions/Linux-syscall-note
  local name=minimal-kernel-$1-$REVISION-x86_64
  rm -rf "$OUT"; mkdir -p "$OUT"
  tar -C "$tree" --sort=name --owner=0 --group=0 --numeric-owner --mtime="$KBUILD_BUILD_TIMESTAMP" -cf - "usr/lib/modules/$release" usr/share/licenses/minimal-kernel | zstd -q -19 -T0 -o "$OUT/$name.tar.zst"
  cp .config "$OUT/$name.config"
  # The GPL asks for the sources next to the binary.
  cp "$WORK/linux-$1.tar.xz" "$OUT/"
  (cd "$OUT" && sha256sum -- * > "$WORK/SHA256SUMS" && mv "$WORK/SHA256SUMS" .)
  echo "kernel $(du -h "$dir/vmlinuz" | cut -f1), modules $(du -sh "$dir/kernel" | cut -f1) ($(find "$dir" -name '*.ko*' | wc -l)), archive $(du -h "$OUT/$name.tar.zst" | cut -f1)"
}

only_config=0
case ${1:-} in --latest) latest; exit ;; --config) only_config=1; shift ;; esac
version=${1:-$(latest)}
[[ $version =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || { echo "not a version: $version" >&2; exit 2; }
fetch "$version"; configure
[ "$only_config" = 1 ] || compile "$version"
