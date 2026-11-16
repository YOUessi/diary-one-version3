# APP117 native acceptance — 2026-10-23

Scope: Device identity/status row; isolated demo state switches; Life and simple navigation glyphs; My lifestyle presentation boundary; first-person personal-content names; inline Account help navigation. Parent task owns UI-DEV-037 and Figma acceptance separately.

Baseline for rollback: `6d3276d80f50bafd49f9d31991d09f721333b5bd` on `codex/app-job-recovery`. No remote push and no physical-phone installation. Final local commit is intentionally left to the parent review/checkpoint step.

## Evidence status

Evidence work directory: `/private/tmp/NexleapAPP117.irm5KF`.

- `UnitFinal.xcresult`: 441 test cases passed, zero failures; 931 parameterized executions reported by Xcode. This precedes the final text-only ownership sweep.
- `UI.xcresult`: 6 tests passed. Screenshot review still found an invisible Sync label caused by inherited foreground color; these images are **superseded**, not accepted visuals.
- `UnitAccepted.xcresult` + `UIAccepted.xcresult`: following Sync contrast and Chinese Memory empty-state improvements; 441 unit cases and 6 UI tests passed. Screenshot review confirmed readable Sync, compact unknown-battery row, complete bottom tab visibility, Chinese captured-count copy, and the honest lifestyle empty state.
- Final frozen-source runs: `FrozenUnit.xcresult` **441 cases passed / 0 failed** (931 parameterized executions), `FrozenUI.xcresult` **6 passed / 0 failed**. Both `DiaryOne` and `DiaryOneInternal` Release simulator builds succeeded. String/symbol inspection confirms neither Release executable contains `APP117_DEVICE_PREVIEW_SESSION`, `DevicePreviewController`, or `APP117DevicePreviewHost`.

Final durable local evidence is under `artifacts/APP117_2026-10-23/`: both frozen `.xcresult` bundles, JSON summaries, build/test logs, final screenshots + attachment manifest, Release binary SHA-256 fingerprints. `superseded-initial-screenshots/` preserves the pre-fix render review for the Sync-contrast issue; use `screenshots/` for accepted final evidence. These binaries/screenshots are intentionally local and ignored by Git; this document and the code/test recipe are versioned.

## Coverage and limitations

### Post-review: Chinese note-removal confirmation

The final live readback confirmed the message body already used `LocalizedStringKey`; the independent review had observed an earlier snapshot. The remaining title and dynamically selected action labels were still rendered verbatim. Those three expressions were corrected, with Chinese confirmation/discard/failure keys. No typography, model, or device behavior changed.

`StoryLocalization.xcresult`: **1 focused UI test passed / 0 failed**, exercising an isolated synthetic memory, selecting Chinese through Account, saving a note, opening removal, verifying the translated title/message/buttons and retaining the saved note via **保留补记**. The screenshot was visually inspected. Both Release simulator targets were rebuilt successfully after this narrowly scoped change; both again exclude preview entry/controller symbols.

Evidence: `story-dialog-ui-summary.json`, `StoryLocalization.xcresult`, `story-dialog-screenshots/`, `story-release-*.log`, and `story-release-binary-sha256.txt` in the same durable artifact directory. The earlier 441-unit/6-UI run plus this one additional affected-dialog test are separate receipts, not a claim that the complete UI suite was rerun after the dialog-only patch. The repeatable script now includes all **7** UI tests when run from scratch.

`d1Caption` remains `Font.footnote` (standard default 13 pt, Dynamic Type enabled); no 18 pt status-text override was introduced. Apparent screenshot magnification must not be confused with point-size values.

The UI test suite exercises live disconnected vs explicit demo connected, battery 82% / 15% / charging 54%, disconnected unknown battery, connecting unknown battery, demo-only sync count, Chinese dark-mode naming, Memory no-evidence state, absence of preview buttons in the normal app, existing local device-name discard, and account theme/language persistence.

The static project guard remains intact: `DiaryOne.xcodeproj/project.pbxproj` SHA-256 `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`. No project-file mutation was needed. Localization syntax and `git diff --check` pass.

This validates the scoped native changes on **iPhone 16 Pro, iOS 18.3.1 simulator**, not the complete 1023 native app, real Bluetooth/device telemetry, real sync, backend lifestyle inference, cloud authorization, or commercial-release readiness. A screenshot of Connected is explicitly a fixture, not proof of hardware integration.

Known remaining baseline work: native Memory still needs full 1023 captured-content browsing and other original feature migration; current new lifestyle evidence detail is a presentation contract rather than an integrated memory-navigation/API result. Broader device sizes, full Dynamic Type matrix and VoiceOver traversal remain separate acceptance gates.

Reproduction recipe: `bash scripts/check_app117_frontend.sh`. `npx --offline native-run ios --list` could not run because the package is not cached; no dependency was downloaded. Target identity was verified using the installed Xcode simulator tool. Initial sandbox-only Xcode warnings were resolved by running the authorized simulator checks outside the restricted shell sandbox.
