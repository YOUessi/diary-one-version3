# APP118 — Life import status and cold-start cover

Date: 2026-10-23. Baseline: `69df8fffebbcfa0a687126ce1e6b3f2507d8f5dc`.

## User-requested scope

- Replace the unexplained Life spinner with an inline, narrow import-status area below the fixed header and above daily content.
- Show actual local import progress, successful local save, duplicate-only selection, cancellation and failure; do not claim backend processing before integration.
- Add a short black/white Nexleap / Just Explore cold-start cover, no entry button.
- Keep media selection, byte copying, original capture time, location, source identity and storage/commit semantics unchanged.

## Diagnosis and evidence limits

1. `DiaryHomeView` had no explicit `ProgressView` for import. Its `.refreshable` modifier was the only source of a system refresh control on this screen. This is code-level attribution of the unlabelled refresh affordance; it is **not** a reproduction of a specific iOS stalled-refresh defect from the user's screenshot.
2. Import lifecycle remained inside `DiaryOneAppModel` / `InternalMaterialImportView`. Life received only a data revision, so it could not explain copying, cancellation, successful local storage or failure.
3. Archive history deliberately lists accepted memory results, not arbitrary imported files. Therefore older selected media can be stored correctly while Today remains empty and history has no new chapter. This is not proof that import failed.
4. Existing startup had no branded app-managed cover and generated an empty system launch dictionary. A follow-up approved project change in `APP-ENG-118` adds persistent system launch configuration; see its exact before/after and validation record.

## Changes

- `LifeImportStatus` is a presentation enum with no algorithm-processing state. Its internal importer adapter is isolated in `DiaryOneInternal/LifeImportStatus+Internal.swift`, avoiding consumer dependency on internal import types.
- The root configuration accepts optional import evidence. For `NEXLEAP_FRONTEND_REVIEW`, the Internal app forwards actual progress/outcome and stored-media count on relaunch. The disconnected-generation wording is **not** applied to the legacy cloud-tool-enabled Internal build.
- `LifeImportStatusBanner` appears in the Life scroll content above the date sections. It uses 14 pt title / 12 pt detail, a 15 pt semantic glyph in a 24 pt slot, 16 pt corners, and a minimum 68 pt height; wrapping grows naturally. A known total produces a **linear** progress bar; unknown totals produce descriptive text, never an indefinite spinner.
- Tap opens the existing local import sheet; failure offers reselection there. The sheet repeats the latest status if reopened, and retains the existing per-selection cancellation and atomicity behavior.
- Final review correction: `LifeImportStatus.detail(in:hasDetailsAction:)` defaults to non-actionable copy. `LifeImportStatusBanner` enables the tap invitation only when `onOpenDetails` exists. A failed/cancelled card inside the already-open import sheet therefore reports the result without telling the user to tap a non-interactive card. English/Chinese tests cover both actionable and non-actionable variants.
- During a **real** import, the sheet remains open and its close/interactive dismissal stay disabled until the transaction ends. Progress is visible there. After success/failure/cancellation the user may close it and see the Life status card. The DEBUG Life-progress fixture demonstrates a future reusable display state; it does **not** prove that today's real importer continues in the background or allows dismissal while copying. No background-import redesign is included.
- The redundant `.refreshable` modifier is removed. Local snapshots still refresh on initial load, data revision and foreground activation. No network polling is added.
- Per-day "new recordings on hardware" content is suppressed when a local-import banner owns the same status, avoiding falsely treating imported files as device captures.
- The touched Life day headings, civil-date labels and empty/status copy respect the selected EN/ZH locale. Banner text also supports Dynamic Type. Capture dates are not changed or reinterpreted.
- Empty Today now says “No memories yet today.” / “今天还没有生成记忆。” This describes the absence of generated memories, not the absence of locally imported source files, and does not promise a future generation. Initial loading says “Loading memories…” / “正在读取记忆…”, not Diary. The data-state and date predicates are unchanged.
- `NexleapLaunchSplash` uses the approved wordmark, reversed on black, plus Just Explore. Hold: 1,300 ms; opacity fade: 200 ms (100 ms with Reduce Motion). It covers interaction/accessibility only during cold-root startup. Picker dismissal, tab changes, data refreshes, and foreground return do not intentionally restart it.
- No scheme, backend, album permission, metadata, upload, hardware, algorithm, tab icon or calendar layout changes. The separately approved minimal project configuration change is documented under `APP-ENG-118`.

## Status meanings / future handoff

| UI state | Evidence | Must not mean |
|---|---|---|
| Importing media | Explicit selection being copied locally, actual completed/total | Uploading, algorithm processing |
| Saved to this iPhone | Import transaction committed | Memory generated |
| Already on this iPhone | Duplicate-only committed receipt | New files copied |
| Media on this iPhone | Existing local store count after relaunch | Cloud queue accepted |
| Import didn’t finish | Import operation failed | Existing older media deleted |
| Import cancelled | Selection transaction cancelled | Partial selection saved |

Future sync and generation adapters must add separately verified job identifiers / lifecycle states. Do not start a fake timer that advances this enum into processing or ready. Real capture timestamps, not import timestamps, determine later memory order; no algorithm rules are changed here.

## Final B integration acceptance (supersedes package evidence below)

Final receipt: `docs/checkpoints/evidence/APP-ENG-118/b-accepted/evidence-index.json`. The final package includes the user's selected B glyphs and the reviewed no-action copy correction. **23 unit-test functions / 27 executions and 10 UI tests passed**, with zero failed/skipped tests or reported test runtime warnings. Unit scope includes import presentation, launch contract, diary-refresh regression, notification preferences and B assets. UI scope includes all 4 import tests, all 5 settings tests and one 8-state B tab traversal. 26 screenshots and original xcresults are retained under `artifacts/APP-ENG-118/b-accepted/`.

Final Internal Debug, offline Internal Release and consumer Release builds passed; compiled black-launch checks and project guard passed. Built, explicitly installed and post-UI executable / Swift dylib / Info / Assets.car hashes match. `package-identity.json` records the exact paths and local simulator ZIP hash. Earlier receipts below and `b-final/` remain history, not final package identity.

One test-harness failure is retained: a normal build removed the embedded test bundle, so the first unit run did not start. Final Internal `build-for-testing` restored correct packaging and the rerun passed. The UI runner and Internal app share one DerivedData, preventing stale neighboring-package substitution. The prior cold-start footage predates B; launch code is unchanged, and the final bundle's black-color contract plus foreground non-replay were retested. No new claim is made that this older footage depicts the final B package.

Physical iPhone acceptance remains separate. The coordinator's read-only device check reported GD iPhone unavailable; this task neither installed nor uninstalled a real phone. No user's media or remote service was used in these fixtures.

## Earlier checks (preserved chronology)

- Xcode project guard initially passed at `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`. The later approved persistent launch configuration was validated and accepted at `fb49828304491f1d3c1b01500593c731a1df017a4e681ca3f3fb97513e86dcce`; guard now passes. Before/after project files and manifests are preserved under `docs/checkpoints/evidence/APP-ENG-118/ProjectGuard/`.
- Initial focused unit run: 7 / 7 passed, `/private/tmp/Nexleap038ImportUnit.xcresult`.
- Consumer-target build exposed an internal-type dependency; fixed by moving the adapter to the Internal directory. The failed receipt is retained: `/private/tmp/Nexleap038ImportUI-Retry.xcresult`.
- Final focused unit/regression run passed: 12 test functions / 13 parameterized executions, `/private/tmp/Nexleap038ImportUnitFinal.xcresult` (7 new presentation tests plus existing diary-refresh cases).
- Intermediate UI validation passed 4 tests at `/private/tmp/Nexleap038ImportUI-Polish.xcresult`. Its screenshots in `Nexleap038ImportScreenshotsFinal/` contain the earlier empty-Today wording and are **superseded** by the explicit-final package below; they remain available for comparison.
- Final ordinary builds passed for both schemes × Debug/Release, without command-line launch configuration overrides. The frontend-review Release configuration also passed. Final focused launch/import/refresh tests passed 13 test functions / 14 executions at `Nexleap038LaunchContract.xcresult`, including actual compiled black launch color in both appearances.
- Final UI acceptance is `Nexleap038ImportUI-ExplicitFinal.xcresult`: 4 passed, zero failures/skips/runtime warnings. It uses the explicitly built and installed `DEBUG DIARY_ONE_INTERNAL NEXLEAP_FRONTEND_REVIEW` app, and requires the new Chinese empty-state copy. Executable, Swift debug dylib and Info hashes match the build **before and after** testing. Use the same DerivedData for the UI runner and Internal package because XCTest can reinstall its neighboring Internal app by bundle ID; manually installing once is not sufficient evidence. See the install JSON receipt.
- Final held frame: `artifacts/APP-ENG-118/screenshots/Nexleap038LaunchHeldExplicitFinal.png`. It includes the final contrast adjustment and shows pure black / white wordmark / Just Explore / no entry action. `Nexleap038LaunchColdExplicitFinal.mp4` and extracted transition frames preserve the system black launch surface and subsequent logo. Sampled launch frames show no white launch surface before the intended light-mode Life screen. App-managed timing is 1,300 ms hold + 200 ms fade; OS animation/scheduling is outside that timer.
- All original xcresult receipts, retained failures, build logs, superseded screenshots and final screenshots/video are copied under the repository's ignored `artifacts/APP-ENG-118/`. Final screenshot directory: `artifacts/APP-ENG-118/screenshots/Nexleap038ImportScreenshotsExplicitFinal/` (8 frames plus export manifest). New Chinese dark and English saved frames were visually inspected. Compact test summaries, install hashes, and the guard snapshots are retained in `docs/checkpoints/evidence/APP-ENG-118/` for Git handoff.
- UI fixtures are explicitly DEBUG-only, isolated under UUID namespaces and never use the user's library. These results do not establish real-iPhone or backend integration acceptance.

## Rollback

Revert only the APP118 files and call-site changes after preserving any later work. For the separately approved launch configuration, roll back the scoped Xcode references/overrides, xcconfig, launch plist, color asset, validation-script hook and corresponding guard manifest **as one set**, following `APP-ENG-118-launchscreen-2026-10-23.md`. Never adjust only the checksum to conceal drift. Do not reset the whole repository, reinstall an incompatible storage build, uninstall the App or remove media. Baseline and previous installation remain separately recorded in `RELEASE_1023_2026-10-23.md`.
