# In-place updates — plan

**Spec:** `docs/superpowers/specs/2026-12-22-in-place-updates-design.md`, approved
by Tom 2026-12-22 ("whatever your recommend"): Sparkle, the signing key and
Developer ID. Executed inline in one session.

## What reading Sparkle 2.11.0's source changed

- `SUUpdateValidator` accepts an ad-hoc signed app ("adhoc signing can be used
  at minimum") and a change of signing identity, as long as the EdDSA key is
  the same. So Developer ID can come after the first release that has the
  updater. The spec's open question is answered in source, not yet in practice.
- A check refused through `mayPerformUpdateCheck` still stamps the last-check
  date, so it would wait another full day. The app therefore keeps its own
  schedule: `SUEnableAutomaticChecks` NO, `SUAllowsAutomaticUpdates` and
  `SUAutomaticallyUpdate` YES. Sparkle's timer, first-launch question and
  one-week reminder then never run.

## Global constraints

- Nothing takes the keyboard or restarts the app unless Tom chose the menu item.
- A build has a feed only if the release script gave it one (`UPDATE_FEED_URL`,
  empty by default), so development, trial and test builds never update.
- Tests touch no network and never start Sparkle.

## Tasks

1. **Policy** — `Sources/Core/Updates/UpdatePolicy.swift`, tests in
   `Tests/Core/UpdatePolicyTests.swift`. Pure: `isOperating(_:now:)` and
   `shouldCheck(...)`. Operating = radio connected, an open log's window is
   running, or a contact in the last two hours (POTA and event logs have no
   window).
2. **Updater** — `Sources/App/AppUpdater.swift` over an `UpdateEngine`
   protocol, tests with a fake in `Tests/App/AppUpdaterTests.swift`.
   `SparkleUpdateEngine` is the only file that imports Sparkle. Project:
   package pinned to exactly 2.11.0, Info.plist keys, two mach-lookup names.
3. **Surface** — "Check for Updates…" (⌥⌘U) in the app menu; one grey line in
   the notice strip, hidden while operating. README and keyboard table.
4. **Release script** — `Tools/release.sh`: build with the feed, sign nested
   code and app, notarize when a Developer ID exists, DMG, signed appcast.
   Never publishes.
5. **Proof** — compile; release script run; then, when Tom allows an app
   launch, a throwaway bundle id updated from one version to the next, and the
   full suite when he allows a test run.

## Review focus

- A radio connects between the check and the download finishing: nothing shows.
- Mac asleep past a day: one check on wake, not several.
- Clock set back: a last check in the future must not stop checks for good.
- Feed missing or offline: a background check says nothing.
- An update is already waiting: no further background check in that run.

## Bench record, 2026-12-22

Two builds from `Tools/release.sh` under `org.b5n.QSOPartyLogger.updatetest`,
ad-hoc signed, a throwaway key, the feed on this Mac:

- **99.0.1 → 99.0.2.** Opened with a log; one check 60 s later, download and
  staging with no window but the log's own. At quit it became 99.0.2, its
  signature valid, and did not reopen. The log file was byte-identical.
- **99.0.2 opened**, checked, and downloaded nothing.
- **One bit flipped in the DMG:** refused. The app stayed 99.0.1, no window.
- **Suite:** 5557 tests, 2 skipped, 1 failure:
  `WindowFrameMemoryTests.testALoneWindowIsRestoredToTheSavedFrame`. The test
  puts a window's top at y 1120; the attached screen's usable height is 1050,
  and the window was moved down by exactly that. It fails the same way on a
  branch without this change.

Developer ID, later the same day. Xcode signs with a certificate Apple keeps
and notarizes through the account in its settings (`-exportArchive`, method
`developer-id`, destination `upload`, then `-exportNotarizedApp`); no
certificate or password is on this Mac.

- **99.0.1 ad-hoc → 99.0.3 Developer ID:** installed at quit, notarized,
  accepted by Gatekeeper. **Its first open then stopped before any window**,
  in `_libsecinit_appsandbox`, behind a macOS prompt: the sandbox container
  had been made by an app with a different signature. So the change of
  signature costs one prompt, at the first open, and nobody should meet it in
  a contest. The prompt was left for Tom; what follows Allow is not tried.
- **99.0.5 → 99.0.6, both Developer ID, under an id with no older data:**
  updated at quit, opened again, no prompt either time.

Not tried: a download from GitHub, a copy in /Applications, and Check for
Updates… by hand.
