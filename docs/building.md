# Building for a new Unraid release

Each Unraid release with a new kernel needs its own `nvmet-tcp.ko`. Build it
**before** updating your server, because Unraid's kernel config and patches can
be extracted from the release zip.

## With GitHub Actions (normal path)

1. Get the release zip URL for the new Unraid version (stable or RC).
2. **Actions → build → Run workflow**, paste the URL into `unraid_release`.
3. The workflow:
   - extracts `src/linux-*` from the zip's `bzmodules`
     ([`fetch-unraid-meta.sh`](../scripts/fetch-unraid-meta.sh)),
     checking `bzmodules.sha256`
   - builds in `gcc:15.2.0` and publishes release `kmod-<kernel-release>`
   - commits `kernel-meta/<kernel-release>/` back to `main`

Alternatively, run `fetch-unraid-meta.sh` yourself, commit the new
`kernel-meta/<release>/`, and push. Any committed release without a
`kmod-*` release gets built.

If Unraid changes compiler, bump `container:` in
[`build.yml`](../.github/workflows/build.yml). `build-module.sh` prints a
warning when `gcc --version` differs from Unraid's `CONFIG_CC_VERSION_TEXT`.

## By hand

Needs a gcc matching Unraid's, `bc flex bison libelf-dev libssl-dev kmod xz-utils
squashfs-tools unzip`.

```bash
bash scripts/fetch-unraid-meta.sh unRAIDServer-7.3.1-x86_64.zip kernel-meta
```
```bash
WORK=/tmp/kbuild bash scripts/build-module.sh 6.18.33-Unraid kernel-meta/6.18.33-Unraid out/6.18.33-Unraid
```
```bash
bash scripts/package.sh kmod 6.18.33-Unraid out/6.18.33-Unraid dist
```

On a running Unraid server, `kernel-meta` can also be copied straight from
`/usr/src/linux-$(uname -r)/` (you only need `config`, `*.patch` and `drivers/`).

## Safety checks

`build-module.sh` stops if:

- the kernel tarball doesn't match kernel.org's `sha256sums.asc`
- after enabling `NVME_TARGET_TCP`, any config option other than toolchain
  version strings differs from Unraid's
- the module's vermagic isn't exactly `<release> SMP preempt mod_unload`

## Releasing the plugin itself

1. Bump `<!ENTITY version ...>` in `nvmeof.plg` and add a `###<version>`
   entry under `<CHANGES>`.
2. Commit, then tag and push `v<version>`. The `userland` job packages
   `src/` plus pinned `nvmetcli`, `configshell-fb` and `pyparsing` (hashes
   checked) and publishes the release.

Pinned versions live at the top of [`package.sh`](../scripts/package.sh).
