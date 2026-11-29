# Proxmox VE 9.3+: Shared LVM on NVMe over Fabrics

Proxmox VE 9.3 adds **Datacenter → SAN → Add Shared LVM → NVMe over Fabrics**.
Proxmox connects every selected node to one namespace and carves VM disks out
of it as LVM logical volumes. Live migration works because every node sees the
same device.

## 1. Back it with a zvol

```bash
zfs create -s -V 2T -o volblocksize=16k tank/pve-nvmeof
```

- `-s` (sparse) plus discard enabled on the VM disks lets freed space flow back
  to the pool.
- Keep `sync=standard`. Guests' flushes then reach stable storage. A fast SLOG
  helps a lot on HDD pools.
- Whole-zvol snapshots and `zfs send` still work, but only for the whole zvol,
  not per VM.

## 2. Get the node NQNs

In the wizard's **Subsystem** tab, select the nodes and click **Copy Host
NQNs**. Or on each node:

```bash
cat /etc/nvme/hostnqn
```

## 3. Export it

```bash
nvmetcli
/> cd /ports
/ports> create 1
/ports> cd 1
/ports/1> set addr trtype=tcp adrfam=ipv4 traddr=192.168.10.5 trsvcid=4420
/> cd /hosts
/hosts> create nqn.2014-08.org.nvmexpress:uuid:<node-1>
/hosts> create nqn.2014-08.org.nvmexpress:uuid:<node-2>
/hosts> create nqn.2014-08.org.nvmexpress:uuid:<node-3>
/> cd /subsystems
/subsystems> create nqn.2026-01.lan.tower:pve
/subsystems> cd nqn.2026-01.lan.tower:pve
/subsystems/nqn.2026-01.lan.tower:pve> set attr allow_any_host=0
/subsystems/nqn.2026-01.lan.tower:pve> cd allowed_hosts
.../allowed_hosts> create nqn.2014-08.org.nvmexpress:uuid:<node-1>
.../allowed_hosts> create nqn.2014-08.org.nvmexpress:uuid:<node-2>
.../allowed_hosts> create nqn.2014-08.org.nvmexpress:uuid:<node-3>
.../allowed_hosts> cd ../namespaces
.../namespaces> create 1
.../namespaces> cd 1
.../namespaces/1> set device path=/dev/zvol/tank/pve-nvmeof
.../namespaces/1> enable
/> cd /ports/1/subsystems
/ports/1/subsystems> create nqn.2026-01.lan.tower:pve
/> saveconfig
```

## 4. Run the wizard

| Field | Value |
|---|---|
| Discovery Portal | `192.168.10.5:4420` (every nvmet port answers discovery) |
| Subsystem | `nqn.2026-01.lan.tower:pve` |
| Portals | `192.168.10.5:4420` |
| Nodes | the ones you allowed |

The wizard puts LVM on the namespace. **Don't point it at a zvol that already
holds data**: it will be overwritten.

## Notes

- One Unraid server is a single point of failure. If the array stops, every VM
  on this storage loses its disk. Stop those VMs first.
- Snapshots on shared thick LVM were added in PVE 9 as a technology preview.
- Several subsystems work fine, for example one per pool or per tier.
