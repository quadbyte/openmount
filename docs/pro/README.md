# OpenMount Pro

Pro is the signed distribution of OpenMount: the same MIT-licensed code
as [sulthonzh/openmount](https://github.com/sulthonzh/openmount), built
with QuadByte's Apple identity and sold as a one-time purchase.

Pro is not a separate product and holds nothing back from the free
version. The free version is the complete product
(`CONTRIBUTING.md`, `ROADMAP.md` at the repository root). Pro sells what
an open-source project cannot ship: the signature, the store distribution,
the registered sign-in, and the supported build.

## Branch structure

```
sulthonzh/openmount main    the OSS project: canonical source, MIT, free forever
        | fast-forward only
quadbyte/openmount main     read-only mirror of the OSS main
        | merge, never squash
quadbyte/openmount pro      Pro: OSS main plus the Pro-only additions below
                            Pro releases are tagged from here
```

The root documents on this branch (`README.md`, `CONTRIBUTING.md`,
`ROADMAP.md`) are the OSS documents and are never edited here. Editing
them would conflict on every sync. Everything Pro-specific lives under
`docs/pro/` and `Sources/OpenMountPro/`.

## Documents

| Document | Purpose |
|---|---|
| [2026-12-09-development-order.md](2026-12-09-development-order.md) | How work flows from OSS to Pro, and its legal basis |
| [2026-12-09-quadbyte-pro-blueprint.md](2026-12-09-quadbyte-pro-blueprint.md) | What Pro is, what it sells, pricing, build and release pipeline, decision log |
| [2026-12-09-appstore-launch-checklist.md](2026-12-09-appstore-launch-checklist.md) | Release gates for the direct and App Store builds |
| [2026-12-08-fskit-engine.md](2026-12-08-fskit-engine.md) | FSKit engine design and the platform constraints verified on 2026-12-09 |

## What lives on this branch

| Item | Location | Status |
|---|---|---|
| Pro documents | `docs/pro/` | this set |
| Pro-only source | `Sources/OpenMountPro/` | `OfflineSyncEngine.swift` is present but in no build target. It is owed to OSS first; see the development order |
| Pro build script | `scripts/build-pro.sh` | to be built |
| Pro release workflow | `.github/workflows/pro-release.yml` | to be built |

Pro never contains secrets. Signing identities, provisioning profiles and
OAuth client secrets are injected at build time from CI secrets.

## Syncing with upstream

One time:

```bash
git remote add upstream https://github.com/sulthonzh/openmount.git
```

Each sync:

```bash
git fetch upstream
git checkout pro
git merge upstream/main      # a merge commit; never squash or rebase
./scripts/test.sh            # must pass
git push origin pro
```

To have CI validate a sync first, push the merge on a branch and open a
pull request against `pro`, then `gh pr merge --merge`. Never `--squash`
or `--rebase`: `pro` must share upstream history, or every later sync
conflicts.

## Pricing

| Tier | Price | Channel |
|---|---|---|
| Free | $0 | github.com/sulthonzh/openmount (unlimited, the complete product) |
| Pro | $14.99, one-time | Mac App Store |
| Pro (direct) | $19, one-time | quadbyte.com, license key |
| Teams | $49 per seat per year | direct, business buyers (needs a server; later) |
