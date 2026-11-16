# APP-ENG-076 — Memory Home truth correction

2026-09-04. LOCAL IMPLEMENTATION + SIMULATOR REGRESSION PASS; NO PHYSICAL INSTALL; NOT FULL BETA.

## Input and scope

Project APP074 selects the owner's current iPhone as this phase's delivery target. APP075 rechecked the clean App input `2635cc448a42fe1780e2026c999b155adf6551b7` and identified the separate algorithm-release/transport/time-contract handoff gap. This small nonblocking increment implements only the approved M02 truth correction, not that live integration.

Figma authority: `AnkCrNGy0UFNGTibgnTZ1p`, `131:2612` Memory / Home No Topics. Design context and PNG retained in Project APP075. Existing English copy, layout, tokens, icons and navigation are reused; no Figma writes.

## Implementation

- CapturedItemVM requires an explicit photo/video kind; no inference from accessibility text.
- CapturedByYouSummary filters to manualCapture only. Both preview and counts use the eligible list; the count covers the whole list, not four preview slots.
- Internal photoLibraryTest and unspecified deviceCapture sources are excluded. Ordinary no-hardware runtime correctly shows 0 photos · 0 videos, with no invented image items.
- Empty Topics hides the entire section. Populated topic rendering is unchanged.
- Existing fixture declares four photos instead of using the design's unrelated 12/3 sample counts.

No archive format, network client, algorithm input/output, Xcode project or device data changed. No data migration required. See all navigation, real originals service/viewer and Topics service remain unfinished; this is not their acceptance.

## Verification

Existing runner `scripts/test_basic_search_simulator.sh` completed with exit 0 at `/private/tmp/DiaryOneBasicSearch-Gate.eZrkMs`:

- 129 unit functions / 181 expanded cases passed; six new count/source cases.
- 21 UI functions / 22 executions passed. New Home test checks standard and accessibility-XXXL sizes within one test function, with synthetic album-source materials, zero original counts, no Topics and working search entry.
- Zero failures, skips or expected failures.
- Internal Debug build/test and Consumer Debug UI regression passed. Consumer Release simulator build passed separately at `/private/tmp/DiaryOneHomeTruth-build.NtkSsY`.
- Exact prior simulator: iPhone 16 Pro `5533BC47-F129-4D4B-9187-8301DF2AEC4D`, iOS 18.3.1 arm64. The runner restores its original text size.
- Xcode guard unchanged: `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`.

The screenshot review confirms standard-size truth and unchanged style. At accessibility XXXL, existing search placeholder, section header/accessory and bottom-navigation text clip; functional reachability passes but visual acceptance does not. Keep this in Project D5 for Figma-first resolution, not an unapproved style rewrite.

Test summary JSON, two actual screenshots and source/log SHA256s are preserved in Project `04_App/integration_checkpoints/evidence/APP-ENG-076/`. Raw temp xcresults may be pruned and are not the sole long-term acceptance record. No physical phone/media access or model calls occurred.

## Recovery and next work

Branch: `codex/app-memory-home-truth`; planned immutable tag: `app-memory-home-truth-20260904`. The containing Git commit identifies the exact implementation; private remote verification is recorded in Project APP076 after publication. App main and all existing tags remain unchanged.

Prior rollback: APP072 / `app-basic-search-ui-20260904`. Reverting source does not restore deleted user data; this increment deletes no user content. No separate owner installation is requested for this small capability.

Next primary dependency: obtain an immutable algorithm candidate with explicit interface/time/media/failure semantics and a verified secure phone route. Candidate handoff does not require final model-quality acceptance, but must not turn a dirty research workspace or an unavailable service into a claimed release.
