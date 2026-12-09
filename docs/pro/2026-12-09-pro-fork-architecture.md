# Pro fork architecture (superseded)

Superseded on 2026-12-09, a few hours after it was written. Read instead:

- [2026-12-09-development-order.md](2026-12-09-development-order.md): how
  work flows from OSS to Pro, and its legal basis
- [2026-12-09-quadbyte-pro-blueprint.md](2026-12-09-quadbyte-pro-blueprint.md):
  what Pro is and sells, with the decision log
- [2026-12-08-fskit-engine.md](2026-12-08-fskit-engine.md): the engine
  design, with the platform constraints verified on 2026-12-09

What changed:

- Pro is the `pro` branch of this repository, not a private
  `openmount-pro` repository holding private modules.
- The drive limit suggested here (`store.drives.count < maxDrives`)
  contradicted decision 2 and is withdrawn.
- Offline sync and the encryption wizard are planned OSS features on the
  OSS roadmap. They are not Pro-only modules.
- The macOS-only stance, the website outline and the decision log moved to
  the blueprint.
