# Swift Foundation Extensions

The small Foundation helpers every package in the Sidewatch family would otherwise copy, and the one way the family runs an external tool.

- Modules `FoundationExtensions`, `ProcessRunner`, each in `Sources/<Module>` with tests in `Tests/<Module>Tests`; `swift test` is the whole check.
- Swift 6 language mode, tools 6.2, macOS 14+.
- Part of the Sidewatch package family; every package follows the same layout and PR rules.
- Each module's user-facing documentation is `Docs/Modules/<Module>.md`; its last audit is `Docs/Audits/<Module>.md` — read it before auditing, and extend it rather than redo it.

## FoundationExtensions — `Sources/FoundationExtensions`

### Module map
- Every helper, one line each, is the table in `Docs/Modules/FoundationExtensions.md`. Recent: `Support/DiagnosticLog` (a capped local file of things that went wrong: nothing written until a failure, one line of a kind per interval with the rest counted), `Support/ProcessResources` (this process's open descriptors against its limit, and its footprint), `Support/SystemSummary` (which build runs on which macOS and Mac, as lines to paste into a support message; technical facts only, nobody named), `Support/RecencyFormatter` (a list's "3 hr ago" / "Yesterday at 14:05" / "22 Oct", Foundation's own words, so every locale is covered; tests pin en_GB, en_US's U+202F before PM, de_DE), `Support/SingleFlight` (one run at a time, one rerun for the latest request), `Extensions/FileManager+Walk` (a walk under a root that is itself a link, spelled as given), `URL.isSameFile(as:)`, `Extensions/String+PathContainment` (path-in-folder by whole components), `Extensions/URL+ContentStamp` (one `stat`, links followed, nanosecond mtime), `Support/StampedCache` (a bounded memo invalidated by the stamp)


## ProcessRunner — `Sources/ProcessRunner`

### Module map
- `ProcessRunner.swift` — (flat package)

## Rules

Read `CONTRIBUTING.md` for the folder layout and the pull-request rules.

@CONTRIBUTING.md
