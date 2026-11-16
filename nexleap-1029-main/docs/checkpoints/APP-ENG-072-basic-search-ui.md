# APP-ENG-072 — Basic-search UI and freshness

2026-09-04. `LOCAL IMPLEMENTATION / REPRODUCIBLE SIMULATOR GATE PASS / NO PHONE INSTALL`. This is literal text search, not semantic retrieval or completion of the entire internal Beta.

## Input and implementation

Owner accepted APP069's four exact helper-copy changes in APP070. Figma handoff APP071 precedes implementation: Master `AnkCrNGy0UFNGTibgnTZ1p`, page `4:5`, new phase frames `346:122`, `346:168`, `346:239`, `346:285`, `346:330`. Originals, D1 components and tokens are preserved. Project evidence/APP-ENG-070 contains PNGs, hashes, source properties and full clone mapping.

App branch `codex/app-basic-search-ui` starts at `7b9b4a0af92bb923519f0e6354ddc1cc9b9934f8`. Main and historical tags remain unchanged. No project/schema/migration change; project.pbxproj SHA256 remains `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`.

- Diary and Memory search entries share one navigation flow. Explicit keyboard Search/retry runs the current literal matcher; editing cancels old results, blank text returns to guidance. Input survives detail/back and tabs. No automatic network fallback or persisted query history.
- Archive composition shares the saved-note store with the current Chapter source. Explicit storage-namespace identity replaces the entire session/navigation subtree on scope change, while same-scope refresh preserves it. This is local dependency isolation, not new account authentication.
- Presentation reuses admitted query/session tokens, resolves optional local representative media, then revalidates the whole source before publishing. Titles, AI excerpt and tags come from the admitted document, not provider snippets or stale detail text. Missing media does not remove text hits or substitute fixture art. All matching Chapters remain in source order. First two tags display as non-interactive metadata; all existing tags are searchable.
- Root callbacks invalidate search immediately after successful note save/remove and archive refresh. Leaving a page/tab/background hides cached rows and invalidates in-flight query/media/tap checks. Return verifies current source before restoring results. New or deleted non-hit Chapters also invalidate the whole scope. Source failure is never a successful empty answer. Exact MemoryReference opens the existing detail/editor, never a silently rebased revision.
- Overlapping freshness reads and late navigation after leaving are generation-gated. Existing details, editor, thumbnails, custom D1 navigation and tokens are reused; no new design system.

## Verification

Final runner: `/private/tmp/DiaryOneBasicSearch-Gate.35QF1B`. **123 unit functions / 175 expanded cases; 20 UI functions / 21 executions PASS**, zero failed/skipped/expected failures. Adds 12 unit functions / 19 cases and 6 search UI scenarios. Includes both entries, exact detail/back/tab state, saved-note-only hit and removal, empty library, loading/edit cancellation, failure/retry, accessibility-XXXL navigation, plus the existing note/media/root regressions. All content is synthetic and isolated under validated test-session UUIDs.

Consumer Debug and Release builds pass; Internal builds as the unit and UI-test host. Consumer symbol audit has no Internal importer/pipeline/test host matches. Final compact hashes and selected synthetic screenshots are in Project APP072. Full temporary xcresults are not permanent storage.

Reproduce from this App root:

    bash scripts/test_basic_search_simulator.sh <explicit-already-booted-simulator-UUID>

The runner verifies the protected project, lists schemes, tests/builds Internal, installs only to the exact simulator and runs the existing `DiaryOne` UI-test scheme. UI tests are NOT members of the Internal scheme. Search/Build2B tests explicitly launch the isolated Internal bundle; root tests launch consumer. It retains unique input/log/summary/screenshot evidence and restores original simulator text size via an exit trap. This complete runner was executed successfully.

Earlier evidence is retained: the initial wrong-scheme UI invocation ran no tests; corrected initial UI passed at inherited XXXL, not standard visual equivalence. Race-hardening tests passed before the final placeholder-tint/standard-size-fixture correction. The final full gate binds the final source, avoiding claims based only on older runs.

## Boundaries and rollback

No phone install, Photos/container access, real user notes, model download, search API, uploads, algorithm changes or archive migration. Captured by You and Topics shells remain separate work. This is not full Beta, real-model quality or Production acceptance.

Accessibility-XXXL navigation is reachable, but existing fixed-height MemoryTag/AppTabBar visibly crowd/truncate; retain the screenshots and seek a scoped shared-component design decision. Do not call this full accessibility acceptance or silently redesign them. Full-library latency/memory is unbenchmarked; optional detail-media resolution remains serial. Figma named-version API is unsupported; original nodes and immutable PNG/JSON/Git evidence are the actual backup, not a native .fig backup claim.

Save exact source/test/script/doc files in the private App repository with a new annotated `app-basic-search-ui-20260904` tag, and independently verify branch/tree/tag. Source rollback uses a new branch at `app-basic-text-search-core-20260903` or an appended scoped revert, never destructive shared-history reset or phone uninstall. Code rollback does not guarantee indefinite old-binary signing/installability.
