# Troubleshooting

Start here:

```bash
/etc/rc.d/rc.nvmeof status
```
```bash
grep nvmeof /var/log/syslog | tail -50
```

## "nvmet-tcp module not available for kernel ..."

No build exists for `uname -r`, usually right after an Unraid update. Check
the [releases](https://github.com/XtremeOwnageDotCom/unraid-nvmeof/releases)
for `kmod-<your kernel>`. Once it exists, reinstall the plugin from
**Plugins**, or reboot.

## Target is up but a namespace is missing after reboot

The restore skips namespaces whose device doesn't exist. Look for:

```
nvmeof: gave up waiting for N device(s): /dev/zvol/...
nvmeof: restore: ...
```

The usual causes are a renamed or destroyed zvol, or a pool that didn't import.
Fix the device, then:

```bash
/etc/rc.d/rc.nvmeof restart
```

The saved config isn't rewritten on stop, so the missing entry is still there.
It's only lost if someone runs `saveconfig` while the namespace is missing.
Previous versions are in `/boot/config/plugins/nvmeof/backups/`.

## Array won't stop

Something re-exported a device after `unmounting_disks` ran, or the clear
failed. Check:

```bash
ls /sys/kernel/config/nvmet/subsystems
```
```bash
nvmetcli clear
```

## Initiator can't discover or connect

- Port bound to the right IP?
  ```bash
  cat /sys/kernel/config/nvmet/ports/*/addr_traddr
  ```
- Subsystem linked to the port? Check `ls /sys/kernel/config/nvmet/ports/1/subsystems`.
- With `allow_any_host=0`, the client's `/etc/nvme/hostnqn` must be in the
  subsystem's `allowed_hosts`.
- Firewall: TCP 4420 (or whatever `trsvcid` you chose).

## Restore a previous config

```bash
cp /boot/config/plugins/nvmeof/backups/config-<timestamp>.json /boot/config/plugins/nvmeof/config.json
```
```bash
/etc/rc.d/rc.nvmeof restart
```
