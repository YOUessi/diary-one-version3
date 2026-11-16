# APP-ENG-068 — Basic text/tag search core

2026-09-03. **LITERAL SEARCH CORE + OFFLINE REGRESSION PASS. NOT SEARCH UI OR SEMANTIC RETRIEVAL.**

Owner accepted basic existing-text/tag lookup first, deferring semantic search (planning APP067). Branch `codex/app-basic-text-search` starts from APP061 `903819e51c9e1ee58c21d3345ab9ed8f623640cb`, not the semantic experiment branch. APP066 cloud integration proposal is deferred; no model/download/cloud data-flow authorization is inferred.

## Implemented contract

- `BasicChapterSearchService` scans an injected current snapshot, without networking, models, disk indexing or caches. It is opt-in; the session default remains explicitly unavailable, and production UI composition is untouched.
- Whitespace-separated terms use AND within a Chapter, allowing different fields to match different terms. Each term is a literal substring: `tea` can match `steaming`. Locale-specific case and width folding is allowed, accent stripping is not. Chinese continuous input stays continuous; no synonyms, translation, spelling correction, negation or natural-language date parsing.
- Match current title, AI story, saved Your Story and existing displayed tags. Tag labels use the same underscore/hyphen-to-space, lowercased/capitalized convention as the existing Diary/detail adapters; no tag inference or raw media reads. Each tag remains separate evidence. Future label changes must keep these three adapters aligned.
- Keep original strings and content fingerprints; return exact source tokens, no generated snippets/scores. Each Chapter and each matched origin appear once to consumers, even when multiple tag fields match. Keep snapshot order and return all matches, never silently truncate to top K.
- Tag text joins the existing in-memory fingerprint inputs; empty-tag documents retain their old fingerprint semantics. No archive schema or persisted-index migration. Prior tag-bearing snapshots become stale naturally. Empty direct queries, missing locale, wrong scope, duplicate identity and cancellation fail closed.
- The existing session checks source before/after search and rejects stale data. UI save/remove/archive/account invalidation hooks are still a required next step; tests invoking those hooks do not prove a wired page. No caching means new snapshots see edited/deleted text without an index rebuild.

## Verification

- Internal full unit run: **111 test functions / 156 expanded cases PASS**, zero failed, skipped or expected failures. Increase over APP061: **15 functions / 28 expanded cases**.
- New coverage: all four origins, Chinese/English, case/full-width/Turkish locale/canonical accents/emoji, intentionally absent semantic/cross-language recall, multi-term AND, field boundary safety, repeated tags, full 70-result order, 50,000+ character note tail, empty/no-match, invalid requests, stale tags and cancellation. Archive/session test covers displayed tags, save/edit/remove, fresh store/session construction, AI text remaining independently searchable, legacy-note exclusion and day deletion. All fixtures constructed; no real user archive/photos/notes.
- Consumer Debug simulator build PASS; Internal compiled as test host. Simulator iPhone 16 Pro `5533BC47-F129-4D4B-9187-8301DF2AEC4D`, iOS 18.3.1 arm64.
- Project guard and whitespace check PASS. Xcode project SHA256 remains `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`. No project/target membership, UI, Figma, algorithm or schema changes.
- Fresh temporary reports: `/private/tmp/diary-app068.hOhrxQ/` (not permanent storage). Durable compact evidence is in Project `04_App/integration_checkpoints/evidence/APP-ENG-068/local_verification.json`.

Reproduce from this App root with a fresh unique output directory:

    xcodebuild -list -project DiaryOne.xcodeproj
    xcodebuild -project DiaryOne.xcodeproj -scheme DiaryOneInternal -configuration Debug -sdk iphonesimulator -destination 'platform=iOS Simulator,id=5533BC47-F129-4D4B-9187-8301DF2AEC4D' -derivedDataPath <unique-dir>/DerivedData -resultBundlePath <unique-dir>/unit.xcresult test
    xcodebuild -project DiaryOne.xcodeproj -scheme DiaryOne -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath <unique-dir>/ConsumerDerivedData build
    bash scripts/check_xcode_project_guard.sh

## Save, rollback and next gate

Save exact six source/test files plus this checkpoint in the new working branch and annotated `app-basic-text-search-core-20260903` tag; privately sync and independently verify branch/tree/tag under APP055. Do not alter main or previous tags. Source-only rollback uses an old accepted ref on a new branch or an appended revert, not a destructive history reset. No phone install, migration, upload or deletion occurred.

Next: reread current Figma and connect basic search with truthful capability copy, loading/empty/error/cancel/back states, latest-source invalidation, and navigation to the existing Chapter detail. UI changes must follow the established design decision gate. Basic text matching is not completion of the original semantic-search promise or the full internal Beta. Large-library performance, UI automation, Release/device tests and real-world search quality remain unverified; the 70-document and long-tail tests are correctness cases, not performance benchmarks.
