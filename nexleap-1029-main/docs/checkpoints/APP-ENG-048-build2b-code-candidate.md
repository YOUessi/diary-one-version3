# Build 2B — code checkpoint (APP-ENG-048)

Date: 2026-09-03. Status: CODE CANDIDATE / UNIT TESTS PASS / UI AND DEVICE ACCEPTANCE PENDING.

Design authority: APP-ENG-045–047 in the separate planning repo. Figma file AnkCrNGy0UFNGTibgnTZ1p: detail 43:1095; media 292:9; editor 299:2; note entry 305:2; confirmation 302:2. Exact Play SVG comes from 285:4. Original global design and Xcode project structure remain unchanged.

## Contracts

- Exact memory key contains day, result, result revision and chapter. Selected-media arrays (including empty) win over historical moments; no latest-result fallback, fabricated clips or private-library lookup.
- UserStories is separate from immutable AI/raw archives. Schema 1, atomic append-only per-note revision history, compare-and-swap and cross-instance lock. Removal is a tombstone; no autosave/persistent drafts, automatic reattachment, cleanup or cloud sync. Corrupt/unknown note schema fails closed.
- Page-local one-player operation: manual sound-on start, mute per item/session, real duration, seek pause/conditional resume, explicit replay. Below 50 percent visible pauses; fully offscreen releases. Modal/background/interruption/headphone removal pause with no auto-resume. Local file URLs only.
- Thumbnail decoding is bounded to 1200 pixels. Real content never uses fixture illustrations on a missing source.

## Verified evidence

- Unit-03: 57 test functions, 68 expanded cases, 0 failed/skipped; 2026-09-03, iPhone 16 Pro simulator iOS 18.3.1. Includes existing tests plus storage/editor/player contracts.
- DiaryOneInternal test build and DiaryOne consumer simulator build passed. No Swift source warnings in final Unit-03 or consumer logs.
- Xcode guard passed; pbx SHA256 1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e.
- Consumer debug binary has no InternalPipeline / X02Staged / PhotoLibraryImporter / Build2BUITestHost matches in the scoped symbol audit.
- Unit-01 also passed. Unit-02 did not run: destination arch option was unsupported; Unit-03 uses the accepted device-id-only destination. Initial UI compilation found a missing MainActor declaration; corrected before Unit-03. These were not hidden as passing runs.

Ignored local artifacts are kept under artifacts/APP-ENG-048. Text summary is mirrored in the planning checkpoint. The old accepted tag app-ui-build2a-accepted-20260902 remains the device rollback authority; this code checkpoint is not a new accepted delivery.

## Still required

Actual UI navigation/keyboard/dismissal/seek tests, synthetic-media render comparison, long-text and accessibility checks; signed device build/install and owner physical audio/interruption/route checks. A pure-state test does not prove AVFoundation audio or physical behavior. No phone album/container read, new upload, model API, algorithm change, SDK change or GitHub push occurred.
