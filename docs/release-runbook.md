# OpenMount Release Runbook

Release model: **Continuous Delivery with milestone releases and a
verified release gate.** CI gates every merge; main is always
releasable; you tag at milestones; the runbook verifies each release
end-to-end before users see it.

Release cadence: tag when enough changes accumulate to be worth a
version bump. Empty releases train users to ignore release notes.

Versioning: SemVer (`vX.Y.Z`). Pre-release candidates use
`vX.Y.Z-rcN` (see "When to use a release candidate" below).

## Overview

Three phases, each with a hard gate:

```
Phase 1: Verify       ->  deep audit + gate review + dry-run
Phase 2: Prepare      ->  release branch -> notes/ROADMAP/plist/README -> merge
Phase 3: Ship         ->  tag -> release workflow -> tap cask -> verify install
```

Every step below is mandatory. Do not skip. The v0.5.0 release
(2026-12-10) is the canonical worked example; its four audit blockers
(broken tap cask DSL, FinderSync never landed, universal pipeline
untested, stale numbers) are why this runbook exists.

---

## Phase 1: Verify (pre-release audit)

### 1.1 Deep audit

Dispatch the explore agent with the 10-area checklist:

| Area | What to check |
|---|---|
| README truth | Every claim matches reality; links resolve; no stale numbers |
| Release workflow | `release.yml` is current; the universal flag flows through |
| Tap cask | Version, sha256, arch pin, DSL syntax are all current |
| Test suite | CI green on main; test count known; no new flaky tests |
| Documentation set | ROADMAP, CONTRIBUTING, SECURITY, FORKING, ARCHITECTURE, provider matrix |
| Feature completeness | Every feature claimed in the release notes actually exists on main |
| Provider catalog | `ProviderCatalog.swift` cases match the README's claims |
| Commit history | No secrets, no em-dashes, no debugging cruft, no unmerged work |
| Branding consistency | Brand.swift = Info.plist = README = tap cask |
| Icon and assets | README icon = app icon; screenshot current |

**Gate**: zero blockers. Fix every BLOCKER before proceeding.

### 1.2 Gate review

Dispatch the code-reviewer agent for the adversarial pass. It must
emit `RELEASE: READY` as its first line. If it emits `RELEASE: HOLD`,
address the blockers and re-run.

**Gate**: `RELEASE: READY`.

### 1.3 Release dry-run

```bash
gh workflow run Release --repo sulthonzh/openmount
```

(`dry_run` defaults to `true`; this exercises the full pipeline
without publishing.) Monitor at:

```bash
gh run watch $(gh run list --repo sulthonzh/openmount --workflow Release --limit 1 --json databaseId --jq '.[0].databaseId')
```

Verify in the logs:
- `Built build/release/OpenMount (release, universal: arm64 + x86_64)`
- `check-coverage: OK`
- `check-stub-ports: OK`
- The `.zip` and `.zip.sha256` are uploaded as workflow artifacts

**Gate**: the dry-run succeeds and the universal binary is confirmed.

---

## Phase 2: Prepare (the release branch)

### 2.1 Create the release branch

```bash
git fetch origin main
git switch -c release/vX.Y.Z origin/main
```

### 2.2 Write the release notes

File: `docs/releases/vX.Y.Z.md`

Structure (match the v0.5.0 example):

1. **Highlights**: what shipped, why it matters (one paragraph per item)
2. **Distribution**: brew command, direct download + Gatekeeper
   guidance, fork capability
3. **Engineering**: test count, coverage, verification steps
4. **Upgrading**: breaking changes, migration steps, "configs load
   unchanged" if true
5. **Known limitations**: what is NOT in this release (honest; if a
   feature was cut, say so plainly)

Without this file, the release workflow fails closed and nothing is
published (the publish step hard-fails before creating the release).

### 2.3 Update ROADMAP.md

- Bump the `## Shipped` header to `vX.Y.Z`
- Add the new headline items to the Shipped list

### 2.4 Bump Info.plist

```bash
BUILD_NUMBER="$(python3 scripts/brand.py build-number X.Y.Z)"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString X.Y.Z" Packaging/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" Packaging/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString X.Y.Z" Packaging/findersync/Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" Packaging/findersync/Info.plist
```

(Yes, the release workflow also stamps both plists. Monotonic integer
`CFBundleVersion` via `scripts/brand.py build-number` guarantees Launch
Services always prefers newer builds over legacy `CFBundleVersion = 1`
copies.)

### 2.5 Audit the README

Check every version-specific claim:

- Provider counts match `rclone help backends` output (reproducible)
- Competitor table cells are current (our own cells say "No", not "-")
- Install instructions match the actual tap
- Architecture claims match the actual binary (universal or arm64)
- No "70+", "60+", or other inflated numbers

### 2.6 Commit, push, PR, merge

```bash
git add -A
git commit -m "release: vX.Y.Z - release notes, ROADMAP, Info.plist, honest numbers"
git push -u origin release/vX.Y.Z
gh pr create --repo sulthonzh/openmount \
  --base main --head release/vX.Y.Z \
  --title "release: vX.Y.Z preparation" \
  --body "The complete vX.Y.Z release preparation. [list blockers resolved]"
```

Wait for CI green, then merge.

**Merge sequence (compliant with the main-protection ruleset):**

```bash
# 1. Sync the PR branch with main: the strict up-to-date policy
#    requires it, and sibling sessions push to main frequently (a
#    PR goes BEHIND within minutes - that is what "Repository rule
#    violations found" on merge means, not a ruleset bug).
gh pr update-branch <number> --repo sulthonzh/openmount

# 2. Wait for BOTH required checks green on the NEW head (CI takes
#    ~10 minutes): build-and-test and attribution-audit. CLEAN in
#    mergeStateStatus means green AND up to date.
gh pr view <number> --repo sulthonzh/openmount --json mergeStateStatus

# 3. Merge immediately, by PR NUMBER (never "the first open PR" -
#    renovate opens PRs weekly and an unqualified merge can take it).
gh pr merge <number> --repo sulthonzh/openmount --merge --delete-branch
```

NEVER delete or disable a ruleset to merge: the ruleset IS the
protection, and the restore path can delete the wrong ruleset when
more than one exists. Ruleset changes are reserved for deliberate
owner-directed history surgery (AGENTS.md section 1) and must be
re-enabled in the same session. PRs #37, #38, #40, #42 and #45 all
merged through the compliant sequence above with the ruleset active.

**If the merge still fails after the workaround**: the
attribution-audit job may be stuck in the macOS runner queue (15+
minutes under capacity pressure). Options: re-run the failed job
(`gh run rerun <run-id> --failed`), or temporarily move
attribution-audit to `ubuntu-latest` (it is bash + gh; no macOS
needed).

**Gate**: CI green, PR merged to main, ruleset restored.

---

## Phase 3: Ship (tag, release, tap, verify)

### 3.1 Tag and push

```bash
git fetch origin main
git tag vX.Y.Z origin/main
git push origin vX.Y.Z
```

The release workflow triggers automatically: test battery -> universal
build -> make app -> zip + sha256 -> GitHub release with the notes
from `docs/releases/vX.Y.Z.md`.

### 3.2 Wait for the release workflow

```bash
gh run watch $(gh run list --repo sulthonzh/openmount \
  --workflow Release --limit 1 --json databaseId --jq '.[0].databaseId')
```

Typical time: 6-8 minutes.

**Gate**: workflow succeeds; release assets exist on GitHub.

**If the workflow fails mid-run**:
- Check which step failed: `gh run view <run-id> --log-failed`
- Test battery failure: the change is not ready; fix and re-tag
- Build failure: check the Swift/compiler errors in the log
- Notarize/sign failure: the signing secrets may be misconfigured
  (this repo never enrolls, so this step is skipped in unsigned mode)
- Packaging failure: the `lipo` or `ditto` step may have failed;
  re-run the dry-run to reproduce
- A flaky test failure: re-run the failed jobs (`gh run rerun
  <run-id> --failed`); if it passes, the release is safe

**If you need to start over**: delete the tag and release, fix, re-tag:
```bash
gh release delete vX.Y.Z --repo sulthonzh/openmount
git push origin :refs/tags/vX.Y.Z
# fix the issue, then re-tag
```

### 3.3 Fill the tap cask sha256

```bash
SHA=$(curl -sL \
  https://github.com/sulthonzh/openmount/releases/download/vX.Y.Z/OpenMount-X.Y.Z-macos.zip.sha256 \
  | cut -d' ' -f1)
echo "sha256: $SHA"
```

Then update the tap:

```bash
cd /tmp && rm -rf homebrew-tap
gh repo clone sulthonzh/homebrew-tap -- -q && cd homebrew-tap
```

Edit `Casks/openmount.rb`:
- Bump `version` to `X.Y.Z`
- Replace `sha256` with the value from the release sidecar
- Confirm `uninstall quit: "org.openmount.app"` is present (so Homebrew 7
  quits the running app before replacing it, refreshes Launch Services,
  and reopens the updated app automatically while mounts stay alive)
- Remove `depends_on arch: :arm64` (the binary is universal)
- Review the `caveats` text (version-specific notes if any)

```bash
ruby -c Casks/openmount.rb   # syntax check
git add Casks/openmount.rb
git commit -m "openmount X.Y.Z"
git push origin main
cd - && rm -rf /tmp/homebrew-tap
```

### 3.4 Update the tap README

Bump the "Current release" line to `X.Y.Z` and note any architecture
or feature changes.

### 3.5 Verify brew upgrade

```bash
git -C /opt/homebrew/Library/Taps/sulthonzh/homebrew-tap fetch origin
git -C /opt/homebrew/Library/Taps/sulthonzh/homebrew-tap reset --hard origin/main
brew upgrade --cask sulthonzh/tap/openmount
brew list --cask --versions openmount
```

**Expect**: `openmount X.Y.Z`

### 3.6 Verify the installed app

```bash
/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" \
  /Applications/OpenMount.app/Contents/Info.plist
```

**Expect**: `X.Y.Z`

```bash
file /Applications/OpenMount.app/Contents/MacOS/OpenMount
```

**Expect**: `Mach-O universal binary with 2 architectures: [x86_64...] [arm64]`

Verify the running process is executing the newly installed binary (not
an unlinked pre-upgrade inode in RAM):

```bash
DISK_INODE=$(stat -f %i /Applications/OpenMount.app/Contents/MacOS/OpenMount)
PID=$(pgrep -x OpenMount | head -1)
lsof -p "$PID" | grep '/Applications/OpenMount.app/Contents/MacOS/OpenMount'
echo "disk inode: $DISK_INODE"
```

**Expect**: the `NODE` column for the running `OpenMount` PID matches
`DISK_INODE` (and `CFBundleVersion` in `Info.plist` matches
`python3 scripts/brand.py build-number X.Y.Z`).

### 3.7 Cross-verify sha256

```bash
CACHED=$(ls ~/Library/Caches/Homebrew/downloads/*OpenMount-X.Y.Z* | head -1)
shasum -a 256 "$CACHED"
```

**Expect**: matches the `.sha256` sidecar from the release exactly.

**Known brew warnings (cosmetic, not errors):**
- `postflight` deprecation warning: the cask DSL is version-dependent;
  the install succeeds and the quarantine attribute is cleared; the
  warning is Homebrew telling you a newer syntax exists
- Untrusted tap warnings for OTHER taps (airbytehq, localstack, etc.):
  these are from other software on the machine, not OpenMount; our
  tap is trusted (`brew tap-info sulthonzh/tap` shows Trusted)
- If the local tap is stale (brew does not auto-fetch): run
  `git -C /opt/homebrew/Library/Taps/sulthonzh/homebrew-tap fetch origin
  && git -C /opt/homebrew/Library/Taps/sulthonzh/homebrew-tap reset
  --hard origin/main` before `brew upgrade`

### 3.8 Save to memory

Record the release summary, any lessons learned, and any follow-up
items in the agent memory store.

---

## When to use a release candidate

Tag `vX.Y.Z-rc1` instead of `vX.Y.Z` when the change alters:

- The binary's architecture (new target, universal, fat binary)
- How credentials reach rclone (argv/env/RC path changes)
- The build pipeline itself (new steps, new artifacts, new flags)

An RC is NOT needed for: new features, bug fixes, UI changes, test
additions, docs. CI's 100% coverage gate already covers those.

**RC process:**
1. Tag `vX.Y.Z-rc1` (the release workflow runs identically)
2. Let it sit 24-48 hours
3. If no issues: retag as `vX.Y.Z` and proceed with Phase 3
4. If issues: fix on main, re-run Phase 1, tag `vX.Y.Z-rc2`

**RCs are not in the tap cask.** Users who want an RC download it
from the GitHub release page explicitly.

---

## Checklist (print this before every release)

- [ ] 1.1 Deep audit - zero blockers
- [ ] 1.2 Gate review - RELEASE: READY
- [ ] 1.3 Release dry-run - universal binary confirmed
- [ ] 2.2 Release notes written (docs/releases/vX.Y.Z.md)
- [ ] 2.3 ROADMAP.md updated (Shipped section, version)
- [ ] 2.4 Info.plist version bumped
- [ ] 2.5 README numbers audited
- [ ] 2.6 Release branch merged to main (CI green)
- [ ] 3.1 Tag vX.Y.Z pushed
- [ ] 3.2 Release workflow completed (zip + sha256 on GitHub)
- [ ] 3.3 Tap cask updated (version, sha256, arch pin)
- [ ] 3.4 Tap README updated
- [ ] 3.5 brew upgrade verified (installs the new version)
- [ ] 3.6 Installed app verified (version, architecture)
- [ ] 3.7 sha256 cross-verified (cache vs sidecar)
- [ ] 3.8 Memory saved
- [ ] RC needed? Only if the change alters build/output shape
