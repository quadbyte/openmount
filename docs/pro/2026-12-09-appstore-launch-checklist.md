# Pro release checklist

Status: planning. A Pro release happens only after the Apple Developer
Program enrollment and after the platform spikes in the blueprint pass.
The rules behind each item are in
[2026-12-09-development-order.md](2026-12-09-development-order.md).

## A. Prerequisites

- [ ] `pro` is synced with a released OSS tag (development order, rule R7)
- [ ] Spikes A and B passed and their findings are written down
- [ ] Apple Developer Program enrollment (a personal account first)
- [ ] Certificates and profiles:
      "3rd Party Mac Developer Application" and a "Mac App Distribution"
      profile for the App Store build; "Developer ID Application" for the
      direct build
- [ ] App Store Connect app record, with the bundle identifier registered
- [ ] First-party OAuth clients registered: Google, Microsoft, Dropbox
- [ ] Google brand verification and restricted-scope verification
- [ ] A pinned rclone version, built or downloaded, with a SHA256 check
- [ ] An app icon (none exists today)

## B. Legal, every release

- [ ] `LICENSE` ships in the bundle, with the "OpenMount contributors"
      line intact
- [ ] Acknowledgements in Settings/About carry the rclone notice
      (Nick Craig-Wood, MIT)
- [ ] Third-party notices generated from the rclone module graph ship in
      Acknowledgements
- [ ] No Pro build downloads, installs or bundles FUSE-T
- [ ] No secrets in the repository: signing material, profiles and OAuth
      clients are CI secrets only
- [ ] No sponsor, donation or paid-session links in the App Store build
- [ ] Privacy policy URL set in App Store Connect and reachable inside
      the app; privacy labels answered

## C. App Store build

Sandbox and packaging:

- [ ] App Sandbox on. Entitlements: sandbox, network client, network
      server. An App Group only if a spike shows it is needed
- [ ] rclone bundled, signed with exactly two entitlements
      (`com.apple.security.app-sandbox` and
      `com.apple.security.inherit`), placed in `Contents/MacOS` as in
      Apple's guide unless a spike proves another location
- [ ] `otool -L` on the bundled rclone shows only system libraries
- [ ] Packaged with the Xcode toolchain and uploaded with Transporter or
      `altool`
- [ ] Nothing is installed outside the app bundle. No copy to
      `/Library/Filesystems`

Privileged operations, all removed (guideline 2.4.5(v)):

- [ ] No `mount_nfs`. The mount goes through NetFS
- [ ] No write to `/etc/hosts`
- [ ] No mount point creation under `/Volumes`
- [ ] No `osascript` with administrator privileges, no `installer`

Processes and credentials:

- [ ] No process continues after quit without the user's consent
      (guideline 2.4.5(iii))
- [ ] RC is authenticated or on a unix socket. Never `--rc-no-auth`
- [ ] Sign-in works from inside the sandbox

Store rules:

- [ ] No license check, license key or paywall at launch
      (guidelines 2.4.5(vi) and 3.1.1)
- [ ] No link to the direct edition or to another way to pay
- [ ] Updates come only through the App Store

FSKit:

- [ ] The module is an app extension inside the bundle
- [ ] The app is fully usable with the FSKit engine switched off
- [ ] Review notes explain the System Settings toggle, under
      General > Login Items & Extensions > File System Extensions
- [ ] Tested on macOS 26 and on the current shipping macOS

Verification:

- [ ] Fresh launch, no drive added: no outbound network traffic
- [ ] Console shows no sandbox denials through mount, unmount, sign-in,
      cache and logs
- [ ] The full test suite and the end-to-end harness pass
- [ ] A reviewer can mount something without an account (a demo remote or
      a test account in the review notes)

## D. Direct build

- [ ] Signed with Developer ID and the hardened runtime; notarized and
      stapled
- [ ] License key verification, for this build only
- [ ] The FUSE engine detects an existing installation and never installs
      FUSE-T
- [ ] Released as a zip with a SHA256 sidecar

## E. Listing and launch

- [ ] Name "OpenMount". One-time price. Screenshots. Support URL.
      In-app privacy policy linked from Settings/About
- [ ] The text says "one-time purchase". It never says "lifetime"
- [ ] OSS release published first
- [ ] After launch: monitor crash logs and reviews; ship a first update
      within two weeks
