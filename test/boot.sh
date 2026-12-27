#!/usr/bin/env bash
# Boot a built kernel in QEMU, without an initramfs: test/boot.sh out/minimal-kernel-*.tar.zst
# Needs qemu-system-x86_64, a static busybox, e2fsprogs, kmod and zstd. No root, no network.
set -euo pipefail
ARCHIVE=$(realpath "$1"); HERE=$(cd "$(dirname "$0")" && pwd)
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
R=$TMP/root; mkdir -p "$R"/{bin,dev,proc,sys,tmp,mnt}
tar --zstd -xf "$ARCHIVE" -C "$R"; ln -s usr/lib "$R/lib"
release=$(basename "$R"/usr/lib/modules/*); modules=$R/usr/lib/modules/$release
mv "$modules/vmlinuz" "$TMP/vmlinuz"
# busybox does not read compressed modules
find "$modules" -name '*.ko.zst' -exec zstd -q -d --rm {} +
depmod -b "$R/usr" -m /lib/modules "$release" 2>/dev/null || depmod -b "$R" "$release"
cp "$(command -v busybox)" "$R/bin/busybox"
install -m 755 "$HERE/init" "$R/init"
truncate -s 1G "$TMP/root.img"; mke2fs -q -t ext4 -d "$R" "$TMP/root.img"
truncate -s 64M "$TMP/data.img"
accel=(-accel tcg -cpu max); [ -w /dev/kvm ] && accel=(-accel kvm -cpu host)
echo "booting $release with ${accel[1]}"
timeout 300 qemu-system-x86_64 -machine q35 "${accel[@]}" -smp 2 -m 1G -nodefaults -display none -serial stdio -no-reboot \
  -kernel "$TMP/vmlinuz" -append "root=/dev/sda rw init=/init console=ttyS0 panic=-1 quiet" \
  -device virtio-scsi-pci -drive if=none,id=root,format=raw,file="$TMP/root.img" -device scsi-hd,drive=root \
  -drive if=none,id=data,format=raw,file="$TMP/data.img" -device virtio-blk-pci,drive=data \
  -netdev user,id=n0,restrict=on -device virtio-net-pci,netdev=n0 -device virtio-rng-pci -device i6300esb \
  < /dev/null | tee "$TMP/log"
grep -q '^BOOT TEST PASSED' "$TMP/log" || { echo "boot test failed" >&2; exit 1; }
