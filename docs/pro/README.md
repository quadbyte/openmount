# OpenMount Pro

This branch contains the Pro version of OpenMount — the paid, Apple-integrated build.

## What's on this branch

| Item | Location |
|---|---|
| Pro architecture blueprint | `docs/pro/2026-12-09-pro-fork-architecture.md` |
| QuadByte Pro blueprint (modules, pricing, pipeline) | `docs/pro/2026-12-09-quadbyte-pro-blueprint.md` |
| App Store launch checklist | `docs/pro/2026-12-09-appstore-launch-checklist.md` |
| FSKit engine design | `docs/pro/2026-12-08-fskit-engine.md` |
| Org profile template | `docs/pro/quadbyte-org-profile-README.md` |
| Offline sync engine | `Sources/OpenMountPro/OfflineSyncEngine.swift` (to be built) |
| Encryption wizard | `Sources/OpenMountPro/EncryptionWizard.swift` (to be built) |
| License manager | `Sources/OpenMountPro/LicenseManager.swift` (to be built) |
| Pro build scripts | `scripts/build-pro.sh` (to be built) |
| Pro release workflow | `.github/workflows/pro-release.yml` (to be built) |

## Branch structure

```
quadbyte/openmount
  ├── main  ← synced with sulstonzh/openmount (the OSS code, read-only)
  │
  └── pro   ← THIS branch: OSS code + Pro features + Pro releases
              Pro development happens here
              Pro releases are tagged from here (v*.pro tags)
```

## Syncing with upstream

```bash
# Pull the latest OSS changes:
git fetch upstream
git merge upstream/main

# Resolve any conflicts, then:
git push origin pro
```

## Pro features (what we're building)

1. **Offline sync** — mark folders as "keep offline", edit while disconnected,
   sync on reconnect (Mountain Duck charges $49 for this alone)
2. **FSKit local-disk engine** — drives appear as real local disks
   (Apple's restricted entitlement, requires Developer Program)
3. **Encryption wizard** — one-click rclone crypt setup
   (the wizard is the product; the underlying crypto is free)
4. **License manager** — App Store receipt check + direct license key
5. **Notarization + App Store distribution** — the Apple integration

## Pricing

| Tier | Price | Channel |
|---|---|---|
| Free | $0 | github.com/sulstonzh/openmount (unlimited, all OSS features) |
| Pro | $14.99 once | Mac App Store |
| Pro (direct) | $19 once | quadbyte.com |
| Teams | $49/seat/year | B2B |
