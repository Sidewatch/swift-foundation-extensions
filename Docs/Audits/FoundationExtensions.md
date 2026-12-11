# Audit log

Last full audit: **27 Sep 2026**: the package was created that day from the Sidewatch app's
`Extensions/` and `Support/` folders and the four libraries that each carried their own
`StringProtocol+Trimmed`. Add a dated line under *History* when you audit again, and keep
*Known non-issues* current so the next pass skips them.

## What a full audit checks

1. `swift build` warnings (none allowed except those listed under known non-issues) and `swift test` green.
2. Dead code: every declaration referenced somewhere in the package or the family.
3. Every public declaration documented with `///`.
4. Every test mutation-verified: break the helper, watch its test fail, restore.

## Known non-issues

- `AsyncBridge.wait` blocks its thread by design; calling it on the main thread would deadlock
  any operation that hops to main. The doc comment says so; there is no runtime guard.
- `compactDuration` spells its units in English (`d`, `h`, `m`). Localising it is the host's call.

## History

- 27 Sep 2026 — created; 13 tests, each helper mutation-verified (six mutants, six failures).
- 9 Oct 2026 — `URL.realPath` (`realpath(3)`; the app's private copy and `FileRewrite`'s symlink handling move onto it). Test: `testRealPathResolvesLinksTheWayFSEventsNamesThem`; mutant: `resolvingSymlinksInPath().path` in its place fails the `/tmp` → `/private/tmp` assertion.
- 17 Nov 2026 — `DiagnosticLog` and `ProcessResources` added (see the module table). `DiagnosticLogTests` (five; mutants caught: no rate limit, no cap, a cut mid-line, the skipped count lost), `ProcessResourcesTests` (two).
- 11 Dec 2026 — `SystemSummary` added: which build of an app runs on which macOS and Mac, as a few English lines to paste into a support message (the app's name, version and build; macOS's version and build; the Mac's model, chip, cores and memory; the app's language). Technical facts only: no user name, computer name or path. `SystemSummaryTests` (five): the lines as written; a fact that is unknown is left out with no empty brackets, dangling comma or blank line; one core is not plural and memory is rounded to binary gigabytes; a version is worded as macOS words its own ("27.2", "27.2.1"); and read on the Mac running the tests, the version and build equal `operatingSystemVersionString`'s, the model is an identifier and the chip a name, and the text holds no user name, home folder or host name. 18 deliberate breaks, every one failing an assertion (one survived the first round because the test Mac ran a patch release: the version's wording became a function the test feeds a point-zero release).
