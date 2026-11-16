# APP-ENG-115 — R2 result to Diary generic publisher implementation

Recorded 2026-09-05 12:03 CST. Status: `GENERIC OFFLINE IMPLEMENTATION COMPLETE / SELECTED TESTS PASS / BE008 EXACT RESULT NOT YET SELECTED`.

Input authority is App commit `1df6ad6` (`app115-r2-diary-publication-input-20260905`) and Project commit `00431041ccb7158cbe67543720eb973091f9ba9c` (`app-eng-115-result-publication-input`). This record must not be described as live cloud, real-model, real-media, full-suite, Production, or iPhone acceptance.

## Implemented boundary

- `X02V041ResearchAdapter` now exposes only already-admitted Moment, copy, tag, hero, selected-media, evidence and claim fields needed by the existing Diary model. It also validates Moment partition/order, editorial non-emptiness, unique references, media counts, media/Observation quality and motif binding, hero Moment membership, and claim support before any publisher can see them.
- `ResearchDiaryPublisher` accepts only R2, requires the original validated Receipt and manifest bytes, rechecks that every Receipt source is byte-for-byte equal to the current `FileRawAssetStore` ledger, and derives `LocalDay` exclusively from those unchanged local source snapshots.
- The publisher maps visible Chapter/Aha/complete Empty output into existing `DiaryDayResult` models while retaining local original paths, selected-media order and all admitted Moment coverage. A complete Empty result therefore does not mislabel already processed originals as new recordings. `PARTIAL_UNRESOLVED` or `PIPELINE_BLOCKED` writes no curated items and records a failed run instead of a ready success.
- `FileDiaryArchive.publishResultIdempotently` atomically returns an identical deterministic result after retry/reopen, updates the same run, and rejects a same-ID content conflict. Existing `appendResult` behavior remains unchanged for older callers.
- Consumer Diary, Chapter detail, playback, Your Story, search, Figma baseline and Xcode project membership were not changed.

## Selected evidence

Simulator: iPhone 16 Pro, iOS 18.3.1. Command used only the named offline test suites.

- `ResearchDiaryPublisherTests`: 10 expanded cases passed. Covered Chapter+Aha copy/media/original retention, Highlight, complete Empty, partial-unresolved blocking, duplicate publish, process reopen, removed/mutated/cross-day sources, cross-day Receipt and invalid selected-media lineage.
- `X02R2ResearchTests`: all selected R2 admission cases passed after the stricter typed projection.
- `X02V041ResearchTests`: all selected R1 compatibility/admission cases passed after the stricter typed projection.
- Exit status: `0`; no skipped or expected-failure case was observed in the selected run.

## Privacy and external effects

No Photos API, media file read, network request, listener, cloud resource, model call, credential, Keychain value, endpoint, Figma write, phone install or App-container deletion occurred. Test sources and results are bundled synthetic fixtures. The publisher itself has no network dependency.

## Remaining gate

BE008 must finish and provide an accepted Backend commit/tag plus original Attempt, completed Job and result response bodies. Those exact bytes must be copied under a superseding input checkpoint and exercised through `JobRecoveryCoordinator` into this publisher. After that, run the full App suite, Consumer Release, BE004/BE005 provenance and Xcode project guard before claiming APP115 acceptance.

Rollback uses the APP115 input commit/tag or a scoped revert in a separate worktree. Do not hard-reset the shared checkout, remove existing tags, uninstall the iPhone App, or delete its container.
