# Kubernetes with democratic-csi

[democratic-csi](https://github.com/democratic-csi/democratic-csi)'s
`zfs-generic-nvmeof` driver SSHes into the Unraid server, creates one zvol per
PVC, and exports it with `nvmetcli`. With this plugin installed, `nvmetcli` is
on `PATH` and every `saveconfig` the driver issues is persisted to flash.

## Server prep (once)

Create the parent datasets and a TCP port:

```bash
zfs create -p tank/k8s/nvmeof
zfs create -p tank/k8s/nvmeof-snapshots

nvmetcli
/> cd /ports
/ports> create 1
/ports> cd 1
/ports/1> set addr trtype=tcp adrfam=ipv4 traddr=192.168.10.5 trsvcid=4420
/ports/1> saveconfig
/ports/1> exit
```

The driver attaches each PVC's subsystem to the port IDs you list, so the port
must already exist.

## Driver config

```yaml
driver: zfs-generic-nvmeof
sshConnection:
  host: 192.168.10.5
  port: 22
  username: root
  privateKey: |
    -----BEGIN OPENSSH PRIVATE KEY-----
    ...
zfs:
  datasetParentName: tank/k8s/nvmeof
  detachedSnapshotsDatasetParentName: tank/k8s/nvmeof-snapshots
  zvolCompression: lz4
  zvolBlocksize: 16K
nvmeof:
  transports:
    - tcp://192.168.10.5:4420
  shareStrategy: nvmetCli
  shareStrategyNvmetCli:
    nvmetcliPath: /usr/local/sbin/nvmetcli
    # the plugin creates this once the saved config has been restored,
    # so the driver never edits a half-loaded target after a reboot
    configIsImportedFilePath: /var/run/nvmet-config-loaded
    configPath: /etc/nvmet/config.json
    basename: nqn.2003-01.org.linux-nvme
    ports: ["1"]
    subsystem:
      attributes:
        allow_any_host: 1
```

`allow_any_host: 1` is required, because the driver doesn't add host NQNs. Keep
port 1 on a storage-only network.

## Nodes

Nodes need the `nvme_tcp` module and `nvme-cli`. The democratic-csi node image
ships `nvme-cli`. Talos loads `nvme_tcp` out of the box. On other distros:

```bash
modprobe nvme_tcp
```

Make it permanent through your distro's module config.

## Migrating from iSCSI

A PV can't switch CSI drivers. Run the NVMe-oF driver alongside the iSCSI one
with its own `csiDriver.name` and StorageClass. Then move workloads one at a
time: back up and restore into the new class (Velero, K10, VolSync), or copy
data between PVCs.
