# OpenMount Pro blueprint (v2)

Status: planning. This is the second blueprint of 2026-12-09. It
replaces the first one, which assumed a private repository, private
modules and an optional drive limit. Claims about Apple's rules, rclone
and the platform were verified on 2026-12-09 against the sources listed at
the end. How work reaches Pro is defined in
[2026-12-09-development-order.md](2026-12-09-development-order.md).

## 1. What Pro is

Pro is the signed distribution of OpenMount. It is the same MIT-licensed
code as the free version, with Apple-integrated packaging:

- Signed builds: a notarized download, and the Mac App Store
- The FSKit local-disk engine, which only a signed build can ship
- Sign-in with first-party OAuth clients
- A supported build, tested against each macOS and rclone release
- Auto-updates through the App Store

Pro is not a different product. The free version is the product.

## 2. What Pro sells

| Paid value | Why a contributor cannot supply it | Recurring cost |
|---|---|---|
| Signature and distribution: notarized builds, the App Store, auto-updates, the FSKit engine | Needs QuadByte's Apple identity. The FSKit entitlement needs a paid developer team | Apple's program fee and the store commission |
| Sign-in that just works: first-party Google, Microsoft and Dropbox clients with a verified consent screen | The registrations and Google's verification belong to the operator | A Google security assessment every 12 months |
| The supported build: each macOS and rclone release tested before users meet it | Contributors fix what they personally use | Engineering time |
| The Teams service: central config, shared keys, audit log | Needs a server | Hosting |

Test for anything proposed as a paid feature: does it need the operator
every year? If yes, it holds its value. If it is a one-time piece of code,
it will be free somewhere within a year, so it ships as launch value and
not as the moat.

Two projects run this model today:

- **Cyberduck:** free software. The website build is free with a donation
  prompt; the App Store build is sold at a fixed price; it is the same
  software; contributors receive a registration key. Running since 2011.
- **Cryptomator:** "The key functionality of Cryptomator stays the same."
  Its variants differ by cloud integrations, download channel and license.
  Builds made from the source ship without the provider API keys.

## 3. Pricing

| Tier | Price | Channel | What you get |
|---|---|---|---|
| Free | $0 | GitHub, Homebrew | Everything: unlimited drives, every engine that runs unsigned |
| Pro | $14.99, one-time | Mac App Store | The same product, signed: store distribution, auto-updates, the FSKit engine, registered sign-in, the supported build |
| Pro (direct) | $19, one-time | quadbyte.com, license key | The same, as a notarized download |
| Teams | $49 per seat per year | direct, business buyers | Pro plus central config, shared keys and audit logging (needs a server; later) |

Rules for the wording and the money:

- Say "one-time purchase". Never "lifetime" and never "free updates
  forever" (owner decision, 2026-12-09).
- No drive limits and no feature gates on the free version.
- No subscription for the core product.
- On the Mac App Store a paid app cannot charge for upgrades: updates to a
  paid listing are free and Apple offers no upgrade pricing. If a later
  major version deserves a new charge, the options are a new listing or an
  in-app purchase. Decide that when the version exists.
- The direct channel can scope a license key to a major version.
- Keep expectations calibrated. With a free, unlimited twin, conversion
  will be modest. The first blueprint put break-even at 7 App Store sales.

## 4. What each build contains

| Capability | OSS (Homebrew, GitHub) | Pro direct | Pro App Store |
|---|---|---|---|
| NFS engine | yes, mounted at `/Volumes`, usually after an admin prompt | same as OSS | loopback only; the volume mounts inside the app container (spike A) |
| FUSE engine | opt-in; can install FUSE-T | detect-only; never installs FUSE-T | removed |
| FSKit local-disk engine | code present; not shippable unsigned | shipped | shipped, as an app extension |
| Offline sync | planned OSS feature | included | included |
| Encryption wizard | planned OSS feature | included | included |
| Sign-in | rclone's built-in OAuth client | first-party clients | first-party clients |
| rclone | the user's install, or a managed download | bundled, pinned | bundled, pinned |
| Privileged operations | admin prompt for `/Volumes` and the hosts alias | same as OSS | none |
| Mounts after quit | mounts survive and are re-adopted on relaunch | same as OSS | only with the user's consent |
| License check | none | license key | none (it is a paid app) |

Where a row needs behavior that differs from OSS, the switch follows rule
R4 of the development order: it is contributed to OSS first.

## 5. Build and release pipeline

```
OSS tag vX.Y.Z
   | merge into pro (rule R5)
pro commit
   | scripts/build-pro.sh
   |   inputs injected at build time, never committed:
   |   signing identity, provisioning profiles, OAuth client IDs,
   |   the pinned rclone binary (SHA256 verified, re-signed)
   +-- Developer ID build -> notarize -> staple -> zip + sha256 -> direct
   +-- App Store build   -> sandbox, Xcode archive -> upload -> review
```

Still to build: `scripts/build-pro.sh`, `.github/workflows/pro-release.yml`,
the acknowledgements screen, the app icon (none exists today), and the
direct build's license check. A Pro version carries the OSS version with a
Pro build number, so a support request maps to an OSS release.

## 6. Platform facts the pipeline must respect

Verified on 2026-12-09. Each one changes something in the original plan.

1. A sandboxed app mounts NFS only inside its own container, never in
   `/Volumes` (Apple's developer support, 2018). CloudMounter's App Store
   build does exactly that. Mounting into the container broke in macOS
   26.4, and Apple's engineer called it a bug.
2. `rclone serve nfs` has no authentication. Loopback only is the
   mitigation. rclone's remote control accepts a unix socket; keep it
   authenticated and never use `--rc-no-auth`.
3. A rclone built with `CGO_ENABLED=0` links only against macOS system
   libraries, per Go's cgo documentation. Confirm it with `otool -L` on
   the built binary; that is the gate.
4. First-party OAuth clients are injected with `RCLONE_DRIVE_CLIENT_ID`,
   `RCLONE_ONEDRIVE_CLIENT_ID` and `RCLONE_DROPBOX_CLIENT_ID`, with the
   matching secrets. rclone's shared Drive client "is being retired and
   will stop working during 2026". Existing remotes must be signed in
   again after the switch, because tokens are bound to the client that
   issued them.
5. Google's full `drive` scope is restricted. Publishing it needs brand
   verification and a verification that "can potentially take several
   weeks", then an assessment every 12 months.
6. The FSKit module is an app extension. Its entitlement is restricted and
   comes from a paid team's provisioning profile. The user switches it on
   in System Settings. No Mac App Store app is known to ship one. macOS 27
   changed the volume protocols.

None of this is settled until the spikes pass:

- **Spike A:** loopback NFS mounted through NetFS from a sandboxed build on
  the current macOS. Where the volume appears, which apps can use it,
  Finder visibility, unmount, sign-in, and behavior after quit.
- **Spike B:** the FSKit app extension signed with a paid team's profile,
  on macOS 26 and 27, over a staging mount inside the container.
- **Spike C**, only if A fails or its user experience is unacceptable: a
  File Provider sketch, the route Mountain Duck and CloudMounter took.

No App Store submission before the spikes pass.

## 7. Positioning

- macOS only. Every feature is designed for the Mac. Windows is at least
  twelve months away and would be a rewrite.
- The website (`openmount.dev` or `openmount.quadbyte.com`): landing page,
  comparison table, features, download, Pro page, engineering blog.
- The OSS repository carries no Pro or commercial references and keeps it
  that way. Pro is presented only on its own pages.

## 8. Decision log

Decisions by the owner:

| # | Decision | Date |
|---|---|---|
| 1 | No separate naming: both versions are "OpenMount". Same name, icon and brand | 2026-12-09 |
| 2 | No drive limits in the free version | 2026-12-09 |
| 3 | One-time purchase. "Lifetime" is withdrawn | 2026-12-09 |
| 4 | The free version is the complete product. OSS features are never held back | 2026-12-09 |
| 5 | Work flows OSS first, then Pro (the development order) | 2026-12-09 |
| 6 | macOS only | 2026-12-09 |
| 7 | A personal Apple developer account first; migrate to the organization when the company exists | 2026-12-09 |
| 8 | MIT license, the same as rclone | 2026-12-09 |

Proposals, awaiting the owner's confirmation:

| # | Proposal |
|---|---|
| P1 | Pro has no proprietary code. Pro-only code on `pro` is MIT under the root `LICENSE`, as it already is today, and the private `openmount-pro` repository is not created |
| P2 | RC stays authenticated. Never `--rc-no-auth`. The App Store build uses a unix socket |
| P3 | Pro keeps the OSS bundle identifier and data directory, so the direct build is a drop-in upgrade. The App Store build has its own container and needs a one-time import |
| P4 | Pro-only source stays minimal. Where Pro needs different behavior, the switch goes upstream first (rule R4) |

## Sources

- [App Store Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
- [FSKit](https://developer.apple.com/documentation/fskit)
- Apple developer forum threads
  [94733](https://developer.apple.com/forums/thread/94733),
  [821197](https://developer.apple.com/forums/thread/821197)
- [CloudMounter: where the mounted disks are located](https://cloudmounter.net/faq/where-are-the-mounted-disks-located/)
- [Mountain Duck 5 on the Mac App Store](https://blog.cyberduck.io/2025/11/26/mountain-duck-5-now-available-in-the-mac-app-store)
- [Cyberduck FAQ](https://docs.cyberduck.io/cyberduck/faq/)
- [Cryptomator for Android setup](https://docs.cryptomator.org/android/setup)
- rclone: [drive](https://rclone.org/drive/), [remote control](https://rclone.org/rc/),
  [serve nfs](https://rclone.org/commands/rclone_serve_nfs/)
- [Google restricted scope verification](https://developers.google.com/identity/protocols/oauth2/production-readiness/restricted-scope-verification)
