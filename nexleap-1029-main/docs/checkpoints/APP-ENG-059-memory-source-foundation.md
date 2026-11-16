# APP-ENG-059 — Local Memory text-source foundation

Date: 2026-09-03. **LOCAL SOURCE FOUNDATION + UNIT REGRESSION PASS. NOT A COMPLETE SEARCH FEATURE OR DEVICE RELEASE.**

Input: APP057/APP058 in the planning repository, installed Build 2B commit `eb47a8a06241273aa79cbd40ab05905490b1afb6`. Work branch: `codex/app-memory-foundation`. Owner approved saved Your Story in search; this does not authorize text upload. Routine private milestone backup is authorized by APP055.

## Implementation

- Diary and the new source share exactly the old latest-result selection: largest acceptedAt, last append on a tie. An empty replacement does not restore an older result.
- The source reads current accepted Chapter arrays and the exact reference's latest saved note. It never reads note history, legacy chapter.userNote, editor drafts, Moments as first-level documents, Photos or raw media.
- Title, AI Story and Your Story remain separate exact-text sources. The document retains reference, pipelineVersion and recorded run mode; missing mode is unknown, not inferred real-model provenance. Local preview text is not quality evidence.
- Per-source UTF-8 fingerprints preserve Unicode bytes and allow a future index to reuse unchanged AI text after a note edit. The document token additionally includes saved-note version and exact identity. Removal has no note text but keeps the saved version, invalidating pre-removal tokens.
- Targeted currentDocument/isCurrent reads only the requested Chapter's saved note. Replaced/deleted references return nil; corrupt storage, invalid note versions and ambiguous identities/modes throw, not successful empty-search responses. Cancellation cannot return a partial snapshot.

This source is deliberately not composed into Memory UI yet. No keyword search, embedding model, ranking, snippets, Topics, API or persistent index was added. The source fingerprint is not an embedding/index version. Future derived keys need model/chunking/index versions and namespace isolation. This is the initial Chapter-text subset, not the complete algorithm facts/entities/multimodal retrieval contract.

## Consistency boundary

Archive and note reads are not one transaction. A snapshot can finish after a concurrent edit; deterministic tests show its old token is rejected on reread. UI integration must still invalidate query IDs on save/remove/refresh and revalidate displayed candidates. A returned token cannot lock content until presentation. No claim of complete end-to-end deletion/async-search UI consistency is made here.

The adapter reads the existing full archive for scope and only the target note for targeted validation. Initial full enumeration loads each current note. Large-library timing/memory/energy measurements and actual incremental indexing remain future work; tests do not establish production-scale performance. No store format changed and no index migration exists.

## Verification

- Final Internal Debug simulator test: **79 functions / 95 expanded cases passed; 0 failures, 0 skipped**. New ChapterSearchSourceTests: **20 functions / 25 expanded cases**, including save/edit/remove/reopen, unchanged AI fingerprints, same-text newer revision, failed save, stale late read, cancellation, exact identity, replacement/deletion, duplicate identities, provenance ambiguity, corruption and injected-store isolation.
- Consumer Debug simulator build: **PASS**. Internal compiled as the unit-test host.
- Test target: explicitly reused iPhone 16 Pro `5533BC47-F129-4D4B-9187-8301DF2AEC4D`, iOS 18.3.1, arm64. Xcode's test runner used its managed clone; no physical phone was targeted.
- Xcode project guard and whitespace check passed. Protected project SHA256 unchanged: `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`.
- Source and compact result fingerprints are in planning `04_App/integration_checkpoints/evidence/APP-ENG-059/local_verification.json`. Original local logs/result packages: `/private/tmp/diary-app059.FjmLDk/` (temporary artifacts, not a guaranteed retained backup). Durable compact evidence is versioned separately.

Reproduce from this repository, using a fresh unique output directory and the explicit available test destination:

    xcodebuild -project DiaryOne.xcodeproj -scheme DiaryOneInternal -configuration Debug -sdk iphonesimulator -destination 'platform=iOS Simulator,id=5533BC47-F129-4D4B-9187-8301DF2AEC4D' -derivedDataPath <unique-dir>/DerivedData -resultBundlePath <unique-dir>/unit.xcresult test
    xcodebuild -project DiaryOne.xcodeproj -scheme DiaryOne -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath <unique-dir>/ConsumerDerivedData build
    bash scripts/check_xcode_project_guard.sh

Normal sandbox initially prevented simulator/report-cache access; permitted local Xcode access resolved it. Both successful full unit runs are retained locally; the second includes the final added boundary tests. No app test failure was hidden. No new Figma/UI automation, physical tests, Release/device build, API/model-quality evaluation or production-readiness claim.

## Save and rollback

Publish only these source/tests/checkpoint changes on the work branch to the existing private App repo, with a new `app-memory-source-foundation-20260903` tag after commit; verify exact refs. App main, Build 2 branches and old tags stay unchanged. Rollback uses the prior Build 2B commit on a new branch or a revert, not a shared-history reset. No data migration, uninstall, data export or physical update is needed for this source-only checkpoint. Publication evidence lives in the planning checkpoint; local acceptance is not itself proof of remote publication.

Next: complete semantic-retrieval interface/fixtures and algorithm immutable handoff, then implement and test the Figma search states with query cancellation and saved-note invalidation. Topics rules, offline guarantees, provider/data-transfer scope remain open; do not silently decide them in code.
