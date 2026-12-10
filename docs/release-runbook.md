# OpenMount Release Runbook

Every release follows this exact sequence. Run it top to bottom; do not
skip steps. The audit trail from the v0.5.0 release (2026-12-10) is the
canonical example.

## Pre-release (the audit)

1. **Run the deep audit** (dispatch the explore agent with the 10-area
   checklist: README truth, release workflow, tap cask, test suite,
   docs, FinderSync, provider catalog, commit history, branding, icon).
   Fix every BLOCKER before proceeding.

2. **Run the gate review** (dispatch the code-reviewer agent for the
   adversarial pass). It must emit RELEASE: READY before the tag.

3. **Run the release dry-run**:
   ```bash
   gh workflow run Release --repo sulthonzh/openmount
   ```
   (dry_run defaults to true). Verify in the logs:
   - `Built build/release/OpenMount (release, universal: arm64 + x86_64)`
   - `check-coverage: OK`
   - `check-stub-ports: OK`
   - The zip and .sha256 are uploaded as artifacts

## The release branch

4. **Create the release branch** from main:
   ```bash
   git switch -c release/vX.Y.Z origin/main
   ```

5. **Write the release notes**: `docs/releases/vX.Y.Z.md`
   - Highlights (what shipped, why it matters)
   - Distribution (brew, direct download, Gatekeeper guidance)
   - Engineering (test count, coverage, universal binary)
   - Upgrading (breaking changes, migration)
   - Known limitations (honest: what is NOT in this release)

6. **Update ROADMAP.md**: bump the Shipped header to vX.Y.Z, add the
   new headline items to the Shipped list.

7. **Bump Packaging/Info.plist**: CFBundleShortVersionString and
   CFBundleVersion to X.Y.Z. (The release workflow also stamps it, but
   the committed version should not be three versions behind.)

8. **Audit the README for stale claims**:
   - Provider counts (must match `rclone help backends` output)
   - Competitor table (cells accurate, our own cells say "No" not "-")
   - Install instructions (match the actual tap)
   - Version-specific claims (arch, macOS minimum)

9. **Commit, push, PR, merge**:
   ```bash
   git add -A
   git commit -m "release: vX.Y.Z - release notes, ROADMAP, Info.plist, honest numbers"
   git push -u origin release/vX.Y.Z
   gh pr create --title "release: vX.Y.Z preparation" ...
   # wait for CI green, then merge
   gh pr merge --merge --delete-branch
   ```

## The tag and release

10. **Tag and push**:
    ```bash
    git fetch origin main
    git tag vX.Y.Z origin/main
    git push origin vX.Y.Z
    ```
    The release workflow runs: test battery -> universal build -> make
    app -> zip + sha256 -> GitHub release with the notes from
    docs/releases/vX.Y.Z.md.

11. **Wait for the release workflow** (6-8 minutes):
    ```bash
    gh run list --workflow Release --limit 1
    gh run watch <run-id>
    ```

12. **Fill the tap cask sha256**:
    ```bash
    SHA=$(curl -sL https://github.com/sulthonzh/openmount/releases/download/vX.Y.Z/OpenMount-X.Y.Z-macos.zip.sha256 | cut -d' ' -f1)
    cd /tmp && rm -rf homebrew-tap && gh repo clone sulthonzh/homebrew-tap -- -q && cd homebrew-tap
    sed -i '' "s/OLD_SHA/$SHA/" Casks/openmount.rb  # or edit directly
    # Also: bump version, update sha, review arch pin and caveats
    git add Casks/openmount.rb && git commit -m "openmount X.Y.Z" && git push
    cd - && rm -rf /tmp/homebrew-tap
    ```

13. **Update the tap README**: version number, arch notes.

## Post-release verification

14. **Verify brew upgrade works**:
    ```bash
    git -C /opt/homebrew/Library/Taps/sulthonzh/homebrew-tap fetch origin
    git -C /opt/homebrew/Library/Taps/sulthonzh/homebrew-tap reset --hard origin/main
    brew upgrade --cask sulthonzh/tap/openmount
    brew list --cask --versions openmount
    ```

15. **Verify the installed app**:
    ```bash
    /usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" /Applications/OpenMount.app/Contents/Info.plist
    file /Applications/OpenMount.app/Contents/MacOS/OpenMount
    # expect: "Mach-O universal binary with 2 architectures: [x86_64...] [arm64]"
    ```

16. **Verify the sha256 matches**:
    ```bash
    CACHED=$(ls ~/Library/Caches/Homebrew/downloads/*OpenMount-X.Y.Z* | head -1)
    shasum -a 256 "$CACHED"
    # must match the .sha256 sidecar exactly
    ```

17. **Update the main README's version-specific claims** if any numbers
    changed (test count, release version references).

18. **Save the release to memory** (agentmemory memory_save with the
    release summary, any lessons learned, any follow-up items).

## Checklist summary (print this)

- [ ] Deep audit (explore agent) - all blockers resolved
- [ ] Gate review (code-reviewer agent) - RELEASE: READY
- [ ] Release dry-run - universal binary confirmed
- [ ] Release notes written (docs/releases/vX.Y.Z.md)
- [ ] ROADMAP.md updated (Shipped section, version)
- [ ] Info.plist version bumped
- [ ] README numbers audited (providers, competitors, install)
- [ ] Release branch merged to main (CI green)
- [ ] Tag vX.Y.Z pushed
- [ ] Release workflow completed (zip + sha256 on GitHub)
- [ ] Tap cask updated (version, sha256, arch pin if needed)
- [ ] Tap README updated (version number)
- [ ] brew upgrade verified (installs the new version)
- [ ] Installed app verified (version, architecture, signature)
- [ ] sha256 cross-verified (cache vs sidecar)
- [ ] README version-specific claims updated
- [ ] Memory saved
