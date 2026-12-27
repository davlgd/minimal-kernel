# minimal-kernel

A small Linux kernel for x86-64 virtual machines (QEMU/KVM, Proxmox), rebuilt from kernel.org for every stable release.

- **No patch**: the sources of kernel.org, their signature checked, and one configuration file.
- **For virtual machines only**: virtio, NVMe and SATA disks, virtio network. No USB, sound, Wi-Fi or physical network card: it will not suit a physical machine.
- **No initramfs needed** when the root is a plain ext4 partition on a virtio or SATA disk: these drivers are built in.
- **Ready for systemd and containers**: cgroups, namespaces, eBPF, nftables, overlayfs, WireGuard, nested KVM.

This is an experiment, provided as is. The kernel is not signed for Secure Boot.

## Use it

Download the archive from the [releases](https://github.com/davlgd/minimal-kernel/releases), then check where it comes from:

```sh
gh attestation verify minimal-kernel-*.tar.zst --repo davlgd/minimal-kernel
```

It holds `/usr/lib/modules/<release>/`, with the kernel as `vmlinuz`, its modules and its `config`. Unpack it at the root of a system, then make a boot entry with the tools of your distribution:

```sh
sudo tar --zstd -xf minimal-kernel-*.tar.zst -C /
```

## Build it

On Linux, with the usual tools to compile a kernel, plus `pahole`, `gnupg`, `python3` and `zstd`:

```sh
./build.sh                                  # latest stable; or ./build.sh 7.3.11
./test/boot.sh out/minimal-kernel-*.tar.zst  # boots it in QEMU
```

The test starts the kernel without an initramfs, then checks disks, network, cgroups, namespaces, eBPF and that every module loads, except those of KVM.

## Change it

[kernel.config](kernel.config) only lists what differs from the upstream defaults, or must not change with them. The build stops if an option it sets is missing from the result, for instance because it was renamed in a new version, or if one it removes is still there.

Timer frequency, preemption and compiler options are those of the Arch Linux kernel on purpose: this first version is the reference that optimised ones will be compared with.

## Automatic builds

[A workflow](.github/workflows/build.yml) looks every day for a new stable version. It builds it, boots it, and publishes it only if the test passes. A new series (7.4, for example) is picked up when kernel.org calls it "stable", which means its first corrected release.

- Releases are named `v<kernel version>-<revision>`.
- Security fixes arrive through these versions: there is no other follow-up, and only the latest release counts.
- GitHub suspends scheduled workflows after 60 days without activity in the repository. They can be enabled again in the Actions tab.

## Licence

The files of this repository are under [Apache 2.0](LICENSE). The kernel itself is under GPL-2.0, with its sources attached to each release.
