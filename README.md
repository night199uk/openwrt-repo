# openwrt-repo

Shared build and repository tooling for the OpenWrt package projects in
`../`:

- `luci-app-ocean-mode`
- `luci-app-signalk`

The tooling produces one signed package feed containing both projects.

## Layout

```text
../luci-app-ocean-mode/    Ocean Mode package source
../luci-app-signalk/       SignalK router bridge package source
scripts/                   build, sign, and publish tooling
assets/                    landing-page images
dist/                      built .ipk/.apk packages (untracked)
repo/                      generated repository (untracked)
.tools/                    local apk-tools build (untracked)
projects.conf              package projects included in the feed
```

## Build packages

Build both formats for every project in `projects.conf`:

```sh
scripts/build.sh all
```

Build one format or one project:

```sh
scripts/build.sh ipk
scripts/build.sh apk
scripts/build.sh ipk luci-app-signalk
scripts/build.sh apk luci-app-ocean-mode
```

A project can provide `scripts/prebuild.sh`; the build runs it before packaging.
`luci-app-signalk` uses this to cross-compile its Rust router binary.

Standalone packages are written to `dist/`.

## Build inside OpenWrt

```sh
scripts/build.sh openwrt luci-app-ocean-mode --openwrt ~/Development/github/openwrt
scripts/build.sh openwrt luci-app-signalk --openwrt ~/Development/github/openwrt
```

## Generate the repository

```sh
scripts/build.sh repo
```

Generated layout:

```text
repo/
  21.02-glinet/opkg/      # experimental GL.iNet stock 21.02
  22.03/opkg/             # signed opkg feed
  23.05/opkg/             # signed opkg feed
  24.10/opkg/             # signed opkg feed
  25.12/apk/              # signed apk feed
  snapshot/apk/           # signed apk feed for snapshots
  apk/                    # compatibility alias
  opkg/                   # compatibility alias
  keys/apk.pem            # apk public key
  keys/opkg.pub           # opkg usign public key
  keys/opkg.fingerprint   # opkg key fingerprint
  index.html              # end-user installation instructions
```

`Packages`/`Packages.gz` plus `Packages.sig` are the signed opkg indexes.
`packages.adb` is the signed apk-tools 3 index.

`luci-app-ocean-mode` is architecture-independent. `luci-app-signalk`
contains an `aarch64_generic` binary, so the package manager only offers it on
compatible routers.

## Local test server

```sh
scripts/build.sh serve-repo
```

By default this serves `repo/` on port `8000`.

## Signing

Keys are read from `~/.config/openwrt-projects` when present, otherwise from
the legacy `~/.config/openwrt-starlink-offshore` directory. Override with
`--key-dir` or the individual key options:

```sh
scripts/build.sh repo \
  --opkg-sign-key ~/.config/openwrt-projects/opkg.sec \
  --opkg-public-key ~/.config/openwrt-projects/opkg.pub \
  --apk-sign-key ~/.config/openwrt-projects/apk.sec \
  --apk-public-key ~/.config/openwrt-projects/apk.pub
```

The opkg signer uses `usign`. The script searches `USIGN`, `PATH`,
`.tools/usign`, and the local OpenWrt host tools directory. The apk signer uses
the host-side `apk mkndx --sign-key` tool from `.tools/apk` or `APK_BIN`.

Keep private keys outside this repository. Only public keys are copied into
`repo/keys/`.

## Publishing

Upload the generated `repo/` contents to the web root, preserving the directory
layout:

```sh
rsync -a --delete --chown=www-data:www-data repo/ \
  root@your-server:/var/www/starlink.problem-child.org/
```

The landing page is then available at the site root:

```text
https://starlink.problem-child.org/
```

Clients use the versioned feeds:

```text
https://starlink.problem-child.org/25.12/apk/packages.adb
https://starlink.problem-child.org/snapshot/apk/packages.adb
https://starlink.problem-child.org/24.10/opkg
https://starlink.problem-child.org/23.05/opkg
https://starlink.problem-child.org/22.03/opkg
https://starlink.problem-child.org/21.02-glinet/opkg
```

The `apk` and `opkg` top-level directories remain as compatibility aliases for
simple feeds and existing installations.

## Operational note

When Ocean Mode is enabled, its DNS allowlist blocks the repository hostname.
Package updates must therefore be performed while Ocean Mode is disabled, or
the repository hostname must be added to the Ocean Mode infrastructure
exceptions.
