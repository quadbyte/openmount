# Development order: from OSS to Pro

Status: proposed 2026-12-09 for the owner's approval, on the owner's
direction of the same day: work flows from OSS to the paid app, the
open-source version is never held back, and Pro is a one-time purchase
that has to stay worth buying.

## 1. The principle

One product, one canonical source. Every feature is developed in the
open-source project first
([sulthonzh/openmount](https://github.com/sulthonzh/openmount), MIT) and
reaches Pro by merging from there. Pro adds only what an open-source
project cannot ship: a signature, a store listing, registered sign-in and
support.

Why this order and not the reverse:

- **The license allows it.** MIT lets anyone use, modify and sell the
  code, Pro's code included. Code that exists only on `pro` can be copied
  by anyone on the day it is published, so it cannot be what Pro sells.
- **The promise requires it.** The OSS `README.md` says "Free and
  unlimited... Free forever". `CONTRIBUTING.md` says "there is only one
  version, and it is the complete product". A Pro-only product feature
  breaks both.
- **Maintenance punishes the reverse.** Two copies of one feature mean
  every fix lands twice. Within hours of the first Pro-only commit, `pro`
  was 23 commits behind upstream.

## 2. The flow

```
1. Issue or discussion in the OSS repository
2. Pull request to sulthonzh/openmount main
   (tests added, 100% coverage gate, CI green)
3. OSS release: tag vX.Y.Z, GitHub Release, Homebrew cask
4. Sync: merge that tag into pro (a merge commit, never squash)
5. Pro build: the merged commit plus the Pro-only additions
6. Pro release: notarized direct build, then the App Store
```

A Pro release is always built from a `pro` commit whose OSS ancestry is a
released upstream tag, so every Pro version maps to an OSS version.

## 3. Rules

| # | Rule |
|---|---|
| R1 | Feature code lands in OSS first. Pro ships no product feature that has not landed in OSS. |
| R2 | Fixes to shared code go upstream first and sync back. Shared code is never patched on `pro`. |
| R3 | Pro-only additions are limited to the list in section 4. |
| R4 | When the Pro build needs different behavior from the OSS build (no FUSE-T installer, a bundled rclone, sandboxed mount paths), the switch is contributed to OSS first, as a constant in `Brand.swift` or a compile-time flag. Pro sets it at build time. |
| R5 | Sync merges are true merge commits. Never squash or rebase a sync: `pro` must share upstream history. |
| R6 | Nothing secret is committed. Keys live in CI secrets. |
| R7 | OSS releases first. A Pro release never precedes the OSS release it is built from. |
| R8 | Every release passes the legal checklist in section 6. |

## 4. What may be Pro-only

| Category | Examples | Why it cannot live in OSS |
|---|---|---|
| Signing and packaging | entitlements, provisioning profiles, Xcode archive, notarization | Needs QuadByte's Apple identity. The OSS project never enrolls |
| Store distribution | the App Store listing and its updates | Apple's rules bind the listing, not the code |
| Registered sign-in | first-party OAuth clients and Google's verification | The registrations belong to the operator |
| Direct-channel licensing | license key verification, direct build only | Barred in the App Store build; meaningless without a merchant |
| Services | the Teams tier: central config, shared keys, audit log | Needs a server |

Features on the OSS roadmap (offline sync, the encryption wizard, the
FSKit engine) are OSS code. The FSKit engine ships only from Pro because
it needs a signature, not because its code is withheld.

## 5. Current state against the rules

- `Sources/OpenMountPro/Services/OfflineSyncEngine.swift` (238 lines) and
  `Tests/OpenMountProTests/OfflineSyncEngineTests.swift` were written on
  `pro` on 2026-12-09 and described as a Pro feature. On the same day the
  OSS roadmap listed offline sync as a planned OSS feature. That is the
  reverse of this order.
- The engine is in no build or test target (`Package.swift`,
  `scripts/build.sh`, `scripts/test.sh`, `scripts/e2e.sh`), so CI has
  never compiled or tested it.
- Resolution: contribute it to OSS as the implementation of that roadmap
  item, meeting the OSS gates (target membership, 100% coverage, the
  `MountEngine` architecture in `ARCHITECTURE.md`), then sync it back.
  Until then it stays unwired and nothing on `pro` builds on it.

## 6. Legal basis

### Licenses

- **OpenMount: MIT.** "The above copyright notice and this permission
  notice shall be included in all copies or substantial portions of the
  Software." Every Pro build keeps `LICENSE` with the
  "OpenMount contributors" line.
- **rclone: MIT**, by Nick Craig-Wood (`COPYING` in the rclone source).
  A Pro build that bundles rclone ships that notice. The rclone licence
  page and `COPYING` list none of rclone's own dependencies, so the Pro
  build generates a third-party notice file from the module graph and
  ships it.
- **FUSE-T:** free for personal use, with a commercial license when
  embedded in a product. That is how the OSS About panel describes it;
  confirm it against FUSE-T's own license before selling. No Pro build
  downloads, installs or bundles FUSE-T. The direct build only detects an
  installation the user made themselves. The App Store build removes the
  FUSE engine.
- **The name.** MIT does not grant the "OpenMount" name. Pro uses it with
  the project owner's permission; the same person operates both. Other
  forks receive no such grant.

### Contributions

- Contributions to the OSS repository and to `pro` are MIT under each
  repository's root `LICENSE`. There is no contributor agreement, and
  none is needed: MIT is enough for Pro to use the work.
- Code that must stay proprietary cannot live in this public repository,
  because the root license covers it. It would need a private repository
  and a written license or assignment from every author. Pro currently has
  no such code.

### App Store build

Quotes from the
[App Store Review Guidelines](https://developer.apple.com/app-store/review/guidelines/),
read on 2026-12-09:

- 2.4.5(i): apps "must be appropriately sandboxed".
- 2.4.5(ii): "packaged and submitted using technologies provided in Xcode"
  and they "cannot install code or resources in shared locations".
- 2.4.5(iii): no "spawn[ing] processes that continue to run without
  consent after a user has quit the app".
- 2.4.5(iv): no downloading or installing "standalone apps, kexts,
  additional code".
- 2.4.5(v): apps "may not request escalation to root privileges".
- 2.4.5(vi): no license screen at launch, license keys or own copy
  protection.
- 2.5.2: self-contained, no reading or writing "outside the designated
  container area", no downloaded code.
- 3.1.1: unlocking features requires in-app purchase; no license keys; no
  links to other purchase methods.
- 5.1.1: a privacy policy in App Store Connect and inside the app.

### Direct build

The notarized build sold outside the App Store may use license keys. It
still carries the MIT notices and still never installs FUSE-T.

## 7. What this order depends on

- Owner direction, 2026-12-09: OSS features are never held back; Pro is a
  one-time purchase.
- Open, awaiting the owner: whether Pro keeps the OSS bundle identifier
  and data directory, so the direct build is a drop-in upgrade.
  Recommended: yes for the direct build. The App Store build has its own
  container and needs a one-time import of existing drives.

## Sources

- [App Store Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
- [rclone licence](https://rclone.org/licence/) and
  [COPYING](https://raw.githubusercontent.com/rclone/rclone/master/COPYING)
- [MIT license text](https://opensource.org/license/mit)
- OSS documents in this repository: `README.md`, `CONTRIBUTING.md`,
  `ROADMAP.md`, `FORKING.md`, `ARCHITECTURE.md`
