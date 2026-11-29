# NVMe over Fabrics for Unraid

An Unraid plugin that adds the kernel **NVMe/TCP target**, so zvols and other
block devices on your Unraid server can be served to Proxmox VE, Kubernetes,
or any Linux NVMe/TCP initiator. It's lower-latency, lower-overhead block
storage than iSCSI, served by the kernel's own `nvmet` target.

- **Kernel target, not userspace.** No polling cores, no hugepages, no
  container. It's the same `nvmet` code a stock Linux distro ships.
- **Built per Unraid kernel.** CI builds `nvmet-tcp.ko` from kernel.org source
  plus Unraid's own config and patches, then checks the config and vermagic
  before releasing.
- **Survives reboots and array stops.** Config lives on the flash drive. It's
  restored once the pools are mounted and torn down before they export.
- **`nvmetcli` included**, with its own vendored Python libraries so it can't
  collide with `targetcli` from the iSCSI plugin.

## Why this is needed

Stock Unraid builds the NVMe target core into the kernel but leaves the TCP
transport switched off:

```
CONFIG_NVME_TARGET=y
# CONFIG_NVME_TARGET_TCP is not set
# CONFIG_MODULE_SIG is not set
# CONFIG_MODVERSIONS is not set
```

With no module signing and no symbol versioning, a `nvmet-tcp.ko` built from
the same source and config loads cleanly. That one module is what this plugin
provides. See [How it works](docs/how-it-works.md).

## Compatibility

| Unraid | Kernel | Module build |
|---|---|---|
| 7.3.1 | 6.18.33-Unraid | `kmod-6.18.33-Unraid` |

Other versions need a build first, which takes one CI run. See
[Building for a new Unraid release](docs/building.md). If no build exists for
your kernel, the plugin still installs, raises a notification, and leaves the
target down.

Only **TCP** is supported. RDMA would also need the InfiniBand stack, which
Unraid doesn't ship.

## Install

**Plugins → Install Plugin**, paste:

```
https://raw.githubusercontent.com/XtremeOwnageDotCom/unraid-nvmeof/main/nvmeof.plg
```

After install, **Settings → Network Services → NVMe over Fabrics** shows module
state and the current target tree.

## Quick start

Create a TCP listener on your storage network, then export a zvol:

```bash
zfs create -s -V 500G -o volblocksize=16k tank/nvmeof-test

nvmetcli
/> cd ports
/ports> create 1
/ports> cd 1
/ports/1> set addr trtype=tcp adrfam=ipv4 traddr=192.168.10.5 trsvcid=4420
/ports/1> cd /subsystems
/subsystems> create nqn.2026-01.lan.tower:test
/subsystems> cd nqn.2026-01.lan.tower:test
/subsystems/nqn.2026-01.lan.tower:test> set attr allow_any_host=1
/subsystems/nqn.2026-01.lan.tower:test> cd namespaces
.../namespaces> create 1
.../namespaces> cd 1
.../namespaces/1> set device path=/dev/zvol/tank/nvmeof-test
.../namespaces/1> enable
.../namespaces/1> cd /ports/1/subsystems
/ports/1/subsystems> create nqn.2026-01.lan.tower:test
/ports/1/subsystems> saveconfig
/ports/1/subsystems> exit
```

From a Linux client:

```bash
nvme discover -t tcp -a 192.168.10.5 -s 4420
```
```bash
nvme connect -t tcp -a 192.168.10.5 -s 4420 -n nqn.2026-01.lan.tower:test
```

`saveconfig` is all you need. The plugin copies it to flash and restores it on
every array start.

## Guides

- [How it works](docs/how-it-works.md): kernel analysis, lifecycle, persistence
- [Proxmox VE 9.3+](docs/proxmox.md): Shared LVM on NVMe over Fabrics
- [Kubernetes with democratic-csi](docs/democratic-csi.md): per-PVC zvols over NVMe/TCP
- [Building for a new Unraid release](docs/building.md)
- [Troubleshooting](docs/troubleshooting.md)

## Security

NVMe/TCP has no encryption here (TLS needs `CONFIG_NVME_TARGET_TCP_TLS`, which
would change the layout of Unraid's built-in target core). Host access is
controlled only by host NQN allow-lists, or not at all with `allow_any_host=1`.
Bind ports to a dedicated storage network or VLAN.

## Before updating Unraid

Check that a `kmod-<new kernel>` release exists. If it doesn't, the target
won't come back after the reboot, and everything using it loses its disks. Ask
for a build in an issue, or run the workflow yourself on a fork.

## License

GPL-2.0, matching the kernel module it builds. `nvmetcli` is Apache-2.0 and
`configshell-fb`/`pyparsing` keep their own licenses; their notices ship inside
the package.
