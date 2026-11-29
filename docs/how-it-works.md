# How it works

## Why a single module is enough

Unraid 7.3.1's kernel config (`/usr/src/linux-6.18.33-Unraid/config` on the
server) has:

| Option | Value | Meaning |
|---|---|---|
| `CONFIG_NVME_TARGET` | `y` | nvmet core, configfs tree, discovery: built in |
| `CONFIG_NVME_TARGET_TCP` | not set | the missing piece |
| `CONFIG_NVME_TARGET_TCP_TLS` | not set | must stay off (see below) |
| `CONFIG_MODULE_SIG` | not set | unsigned modules load |
| `CONFIG_MODVERSIONS` | not set | no per-symbol CRCs, only vermagic must match |
| `CONFIG_INFINIBAND` | not set | no RDMA stack, so no `nvmet-rdma` |

The built-in core exports everything the TCP transport needs
(`nvmet_register_transport`, `nvmet_req_init`, `nvmet_req_complete`,
`nvmet_sq_destroy`, ...). You can confirm on any Unraid box:

```bash
grep ' __ksymtab_nvmet_register_transport$' /proc/kallsyms
```

The only place `nvmet.h` changes struct layout based on TCP options is under
`CONFIG_NVME_TARGET_TCP_TLS`. Leaving TLS off means the module agrees with the
built-in core about every shared structure.

## How a module is built

`scripts/build-module.sh`:

1. Downloads `linux-<version>.tar.xz` from kernel.org and checks it against
   kernel.org's `sha256sums.asc`.
2. Applies every patch Unraid ships in `/usr/src/linux-<release>/` and copies
   in its `drivers/md` sources.
3. Uses Unraid's `config`, switches on `CONFIG_NVME_TARGET_TCP=m`, and runs
   `olddefconfig`.
4. **Refuses to continue** if any option other than toolchain version strings
   (`CC_VERSION_TEXT`, `GCC_VERSION`, `AS/LD_VERSION`, ...) differs from
   Unraid's config.
5. Builds `vmlinux`, which gives modpost the export table, then
   `drivers/nvme/target`.
6. **Refuses to package** unless the module's vermagic is exactly
   `<release> SMP preempt mod_unload`.

CI runs this in `gcc:15.2.0`, the compiler named in Unraid's
`CONFIG_CC_VERSION_TEXT`.

Unraid's kernel config and patches come from the release itself: `bzmodules`
is a squashfs mounted at `/usr`, and `scripts/fetch-unraid-meta.sh` pulls
`src/linux-*` out of it. That's why a module can be built before you update.

## Lifecycle on the server

| Event | Action |
|---|---|
| Boot (plugin install runs) | Download and verify the userland package and `nvmeof-kmod-$(uname -r)`, extract the module, `depmod` |
| `disks_mounted` | `rc.nvmeof start`: `modprobe nvmet-tcp`, wait up to 90 s for every device in the saved config to exist, `nvmetcli restore`, touch `/var/run/nvmet-config-loaded` |
| `unmounting_disks` | `rc.nvmeof stop`: `nvmetcli clear`, in the foreground, so zvols are released before pools export |
| Plugin installed while the array is running | Starts immediately |
| Plugin removed | Stop, unload, remove files; the saved config stays on flash |

`disks_mounted` runs start in the background so a slow zvol never holds up
array start. Stop is deliberately synchronous: the iSCSI plugin backgrounds its
clear, which can race the pool export.

## Persistence

- Live config: `/etc/nvmet/config.json` in RAM, `nvmetcli`'s default save file.
- Saved config: `/boot/config/plugins/nvmeof/config.json`.
- `/usr/local/sbin/nvmetcli` wraps the real `nvmetcli`. After every run, if the
  live file differs from the saved one, it backs up the saved copy to
  `backups/config-<timestamp>.json` (last 20 kept) and replaces it.

Copying (rather than saving straight to flash) works on both FAT and ZFS boot
devices. `nvmetcli` saves via `fchmod` + `rename`, which FAT handles badly.

The target is **never saved on stop**. If a namespace failed to restore
(missing zvol, renamed pool), saving would silently drop it from the config.

## Files installed

```
/etc/rc.d/rc.nvmeof                          start|stop|restart|status|persist
/usr/local/sbin/nvmetcli                     wrapper (persists after each run)
/usr/local/lib/nvmeof/nvmetcli               upstream nvmetcli, pinned commit
/usr/local/lib/nvmeof/python/                nvmet, configshell, pyparsing (vendored)
/usr/local/emhttp/plugins/nvmeof/            GUI page, array event hooks
/lib/modules/<release>/extra/nvmet-tcp.ko.xz
/boot/config/plugins/nvmeof/                 config.json, backups/, packages/
```
