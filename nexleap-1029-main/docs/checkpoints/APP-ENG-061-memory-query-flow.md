# APP-ENG-061 — Memory query contract and asynchronous flow

2026-09-03. **LOCAL QUERY FLOW / SYNTHETIC CONTRACT TESTS PASS. NO REAL SEARCH ENGINE OR UI DELIVERY.**

Input: APP060 planning checkpoint; App `7b6ffa3ea015250fe02272d633d307be887db37d`, branch `codex/app-memory-foundation`. The existing generation API is not a historical Chapter search service. Algorithm worktree changes remain outside this task.

## Implemented

- `ChapterSearchContract`: provider-neutral request, response, source protocol and admission gate. A query carries query ID, locale, original text and source revision. Returned candidates carry exact document tokens and original-text source fingerprints, never generated display text, scores or answers. Matching the same Chapter through AI text and Your Story produces one hit while preserving provider order.
- `ChapterSearchSession`: newest-query ownership, cancellation, source invalidation, input preservation on failure, and distinct idle/loading/results/noResults/failed/unavailable states. A cancelled or replaced request cannot restore results even if its provider ignores cancellation. Caller cancellation requests task cancellation and conditionally clears only its own operation.
- Response admission checks query/scope/document/source identities and nonempty engine/index labels. Changed source snapshots fail as sourceChanged, not successful noResults. A complete successful response is required; partial responses fail until a paging/cursor contract exists.
- `ArchiveChapterSearchSource` now conforms to the read-only source protocol. Its existing local archive/note behavior is unchanged.
- Default provider explicitly reports unavailable. Test providers are only in the test target. No keyword fallback, fake production matches, UI composition, HTTP provider, model choice, index persistence or generation API change.

Version labels do not prove model identity or semantic quality: concrete providers still need immutable model/index provenance and quality validation. A first complete-response contract is not production-scale pagination.

## Consistency and cost boundary

The session reads the source before and after retrieval, including an empty response. This is a correctness foundation, not an optimized index. The existing archive/source adapter reads all current notes during those snapshots. No embeddings are computed here; no claim about large-library speed, memory, energy or incremental-model cost is made.

Snapshots are not cross-store transactions. Future UI composition MUST invoke invalidateForSourceChange after successful note save/removal and archive/account changes, and cancel when appropriate. The method immediately clears displayed hits and invalidates pending work without automatic retry. Until those hooks are connected and UI-tested, the controller tests are not an end-to-end UI deletion guarantee. Provider cancellation is best-effort and cannot undo an already incurred remote charge; no remote provider is added here.

## Verified

- Internal Debug simulator: **96 test functions / 128 expanded cases passed**, zero failed/skipped.
- New session/admission suite: **17 functions / 33 expanded cases passed**. Coverage includes blank queries, missing locale/provider, validated empty responses, duplicate Chapter matches, query reversal, caller/explicit cancellation, immediate and in-flight source invalidation, independent source reread, invalid returned references/source fingerprints/version fields, partial responses, storage failure and provider failure classification.
- Consumer Debug simulator build: **PASS**. Internal compiled as the test host.
- Reused explicit iPhone 16 Pro simulator `5533BC47-F129-4D4B-9187-8301DF2AEC4D`, iOS 18.3.1 arm64. No physical device target.
- Guard and diff whitespace check passed; project.pbxproj SHA256 remains `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`. No scheme or membership change.

Versioned compact evidence and source hashes: planning `04_App/integration_checkpoints/evidence/APP-ENG-061/local_verification.json`. Full local output: `/private/tmp/diary-app061.pSyjhH/` (temporary, not promised as a durable backup). All test text and responses are constructed, not user data. No real model, visual fidelity, new UI automation, Release build, phone install or production acceptance is claimed.

Reproduce with a fresh unique directory, from this App root:

    xcodebuild -list -project DiaryOne.xcodeproj
    xcodebuild -project DiaryOne.xcodeproj -scheme DiaryOneInternal -configuration Debug -sdk iphonesimulator -destination 'platform=iOS Simulator,id=5533BC47-F129-4D4B-9187-8301DF2AEC4D' -derivedDataPath <unique-dir>/DerivedData -resultBundlePath <unique-dir>/unit.xcresult test
    xcodebuild -project DiaryOne.xcodeproj -scheme DiaryOne -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath <unique-dir>/ConsumerDerivedData build
    bash scripts/check_xcode_project_guard.sh

## Save / rollback / next gate

Save this five-file change as a new work-branch commit and `app-memory-query-flow-20260903` annotated tag; verify exact private remote refs under APP055. Previous APP059 and Build2 tags/main remain unchanged. Roll back on a new branch or with a new revert commit; no data migration, uninstall or phone export is needed.

Next gating choice: a small on-device semantic-search feasibility experiment with invented text, before deciding final phone/cloud architecture. No owner answer or experimental result is inferred here. A provider must demonstrate supported languages (including intended Chinese/English or mixed input), paraphrase recall, entity confusion, true no-match behavior, exact versions, long-text coverage and device resource cost. Only then connect the Figma search screens and persistence invalidation hooks. Topics, actual paging, offline guarantees, API destination and saved-note upload authority remain separate decisions.
