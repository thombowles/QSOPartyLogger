# In-place updates — design

Status: **approved by Tom, 2026-12-22** ("whatever your recommend"), Developer
ID included. Where reading Sparkle's source changed this, the
[plan](../plans/2026-12-22-in-place-updates.md) says so.

## Intent

Tom, 2026-12-22: "I also want this app to get in-place updates so that any time
a new contest or feature is added or updated, the app gets an update without
having to reinstall."

- **Goal:** publish a release once; every installed copy replaces itself.
- **Non-goals:** the App Store; delta updates; a beta channel.
- **Failure even if it works:** a window, a prompt, a restart or a lost
  keystroke while operating; a log harmed by an update.

## What exists today (checked 2026-12-22)

- `thombowles/QSOPartyLogger` and its GitHub Releases are public. Each recent
  release carries one asset, `QSOPartyLogger.dmg`, from `Tools/make-dmg.sh`.
- The app is sandboxed, universal, and **ad-hoc signed**; hardened runtime is
  off. `spctl` rejects the installed 1.11.0. The keychain holds Apple
  Development and Apple Distribution identities, and no Developer ID one.
- There is no update code of any kind, so the first version that has it must be
  installed by hand.
- An ad-hoc signature changes with every build. `project.yml` records that the
  location grant is lost each time, and `KeychainStore` that the keychain asks
  again. Updating more often makes both more frequent.
- Every QSO change is written to disk at once. A log from a newer schema is
  refused by an older build, never rewritten.
- Contests are JSON, and the recent contest commits touch no Swift. The engine
  work they rest on landed in separate commits just before them.

## Approaches

1. **Sparkle 2, feed and download on GitHub Releases (recommended).** The
   standard Mac updater. A sandboxed app cannot replace itself in
   /Applications; Sparkle ships the helper that can. Cost: the project's first
   third-party package.
2. **Our own updater.** No dependency, but we would write and sign the helper
   that replaces an app, which is the part where a mistake breaks the install.
3. **Contest files downloaded separately.** Contests could arrive without a
   restart, but not features. A contest file is only right with the engine it
   was tested against (the golden corpus), so it needs its own version gate,
   signature and rollback, and a score could move under an open log. Article 1
   already rules this way for DXCC entities: "a generator run and a release,
   not a download". Not now; a contest ships as a small release.

## Design (approach 1)

- **Checking:** once a day, in the background, with no first-launch question, on
  the app's own schedule (`SUEnableAutomaticChecks` NO). No check starts while a radio is connected
  or an open log's contest is running. *Added 2026-12-30, on Tom's word:* it also
  checks each time the app opens. The radio does not hold that one check, since a
  log window connects it by itself; a running contest or recent contact does.
- **Installing:** downloaded silently, installed when Tom quits
  (`SUAutomaticallyUpdate`). The app never restarts itself.
- **Telling him:** a quiet "1.12.0 installs when you quit" notice that takes no
  focus. Sparkle's own scheduled prompts, including its one-week reminder, are
  suppressed through its delegate.
- **Keyboard (Article 7):** a "Check for Updates…" menu item with a key; it is
  the only thing that opens an update window.
- **Safety:** each download is checked against an EdDSA public key in the app.
  The private key stays in Tom's login keychain. The feed is signed too.
- **Feed:** `appcast.xml` as an asset of the latest release, at
  `releases/latest/download/appcast.xml`. A release without that asset breaks
  checking until the next one, so the release script must always attach it.
- **Sandbox:** `SUEnableInstallerLauncherService`, plus the mach-lookup
  exception for `$(PRODUCT_BUNDLE_IDENTIFIER)-spks` and `-spki`. The Downloader
  service stays off, since the app already has `network.client`.
- **Tests:** Sparkle sits behind a protocol, so tests never touch the network
  (Article 5). The test host and development builds never start it.
- **Release script:** builds, signs, notarizes if a Developer ID exists, makes
  the DMG and the signed feed. Publishing stays a separate step on Tom's word.

## Known limits

- An update already downloaded before a contest installs at the next quit,
  including a quit during that contest.
- Logs shared between Macs: if a release raises the log schema, the Mac that
  has not updated yet refuses the newer log until it updates.
- Sparkle's source accepts an ad-hoc signed app; no update of this app has been
  tried yet. To be proven with a throwaway bundle id before release.

## Needs Tom

1. Adding Sparkle 2.11.0, a download from its GitHub.
2. Creating the update-signing key in his login keychain.
3. Whether to move to Developer ID signing and notarization. He creates the
   certificate and the notary credential. Without them updates may still work,
   but macOS permissions are asked for again after updates and other Macs warn
   on first install.
