# APP-ENG-118 — Persistent system launch-screen configuration

Status: scoped launch change validated; new project checksum accepted locally. Commit / remote publication remain with the integration owner.
Date: 2026-10-23.

## Authorization / scope

The user requested a black/white Nexleap cold-start experience lasting approximately 1.5 seconds. The coordinating implementation task approved persistent configuration for both App targets, not a script-only switch. No signing, bundle identifier, version, test target, compilation feature flag, source group or hardware/backend behavior changes are authorized here.

Intended project diff:

1. Add one file reference / project navigator entry for the shared launch-only xcconfig.
2. Set that file as base configuration for DiaryOne Debug / Release and DiaryOneInternal Debug / Release.
3. Remove the four target-level `UILaunchScreen_Generation=YES` overrides so the xcconfig's `NO` can preserve the explicit launch dictionary. The coordinating task explicitly approved this necessary four-line priority fix before the protected file was edited.
4. Supply a minimal generated-Info input containing `UILaunchScreen.UIColorName=NexleapLaunchBackground`; its asset is opaque black in every appearance.
5. After both schemes and applicable tests pass, accept the new project checksum in the same change, with exact before/after receipts. The guard is expected to block while the authorized edit remains unaccepted; do not disable or bypass it.

## Preserved before state

- Baseline source commit: `69df8fffebbcfa0a687126ce1e6b3f2507d8f5dc`.
- Protected file SHA-256: `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`.
- Exact file: `evidence/APP-ENG-118/ProjectGuard/project.pbxproj.before`.
- Exact manifest: `evidence/APP-ENG-118/ProjectGuard/accepted_project_state.before.sha256`.
- Pre-edit guard: PASS.

## Display contract

The operating system displays a black launch background before SwiftUI exists. The app then shows the approved white wordmark and Just Explore on that same black background, holds 1,300 ms and fades over 200 ms. There is no entry button. OS launch scheduling is not added to or controlled by the 1.5-second app-managed duration.

## Validation / acceptance

Completed ordinary Xcode-equivalent simulator builds, with no command-line `-xcconfig` or launch override:

| Scheme | Configuration | Build | Built launch dictionary |
|---|---|---|---|
| DiaryOne | Debug | PASS | `UIColorName=NexleapLaunchBackground` |
| DiaryOne | Release | PASS | `UIColorName=NexleapLaunchBackground` |
| DiaryOneInternal | Debug | PASS | `UIColorName=NexleapLaunchBackground` |
| DiaryOneInternal | Release | PASS | `UIColorName=NexleapLaunchBackground` |

The four logs are `/private/tmp/Nexleap038Launch-{DiaryOne,DiaryOneInternal}-{Debug,Release}.log`; products are under `/private/tmp/Nexleap038LaunchDerived/Build/Products/`. All four compiled Info files preserve the existing identifiers (`com.nexleap.diaryone` / `com.nexleap.diaryone.internal`), default version `0.1.0 (1)`, and generated scene manifest. `scripts/check_frontend_launchscreen.sh` passed against all four products.

Additional validation:

- A frontend-review Release simulator build with the existing release-script flags passed, preserving `Nexleap`, version `1.1`, build `1023`, and the black launch dictionary. Its initial sandboxed attempt failed to start Swift macro plugins (`sandbox_apply: Operation not permitted`); the authorized local build retry passed without any source workaround. Both logs are retained.
- `APP118LaunchContractTests` checked the running App Bundle dictionary and the **compiled** `UIColor` in light and dark; RGBA is `0,0,0,1` in both. The combined launch/import/local-refresh run passed 13 test functions / 14 parameterized executions, no failures or runtime warnings. Summary: `evidence/APP-ENG-118/launch-contract-summary.json`.
- Final Internal Debug app was explicitly built with `DEBUG DIARY_ONE_INTERNAL NEXLEAP_FRONTEND_REVIEW`, then explicitly installed before UI testing. Built and installed executable, actual Swift `debug.dylib`, and Info hashes match. Receipt: `evidence/APP-ENG-118/final-simulator-install.json`.
- All four final import UI tests passed against that installed package; the Chinese assertion specifically requires the new “今天还没有生成记忆。” copy. Final summary: `evidence/APP-ENG-118/import-ui-explicit-final-summary.json`. Previous passes are retained as intermediate evidence, not substituted for this final package.
- Cold-start video and held frame were captured from the same installed package. The inspected held frame shows a pure black background, white approved wordmark, Just Explore, and no entry button or reversed raster rectangle. The video also preserves the system launch transition; this is simulator evidence, not physical-iPhone acceptance or a claim about all OS launch timings.
- Final protected-file SHA-256 accepted after these checks: `fb49828304491f1d3c1b01500593c731a1df017a4e681ca3f3fb97513e86dcce`. Guard logic was not disabled or changed. Exact after project and manifest snapshots are beside the before snapshots.

Large local evidence is retained under `artifacts/APP-ENG-118/` (ignored by Git): logs, original xcresult bundles, superseded screenshots, final screenshots and the cold-start recording. The compact JSON summaries and install/guard receipts under `docs/checkpoints/evidence/APP-ENG-118/` are source-controlled inputs to the handoff. No physical phone was installed, no media was uploaded, and no commit/push was performed by this subtask.

## Rollback

Final integration addendum: the later selected B glyphs and reviewed import-copy correction were validated in `evidence/APP-ENG-118/b-accepted/evidence-index.json`: 23 unit functions / 27 executions, 10 UI tests, Internal offline Release and consumer Release all passed. Its package receipt supersedes the pre-B package hashes above. The accepted protected-project hash remains unchanged. Original launch footage is retained as historical visual evidence for the unchanged launch implementation; the final package's compiled launch contract and no-replay behavior were retested.

Rollback the approved launch configuration as a set: its scoped project references/overrides, `Configurations/NexleapLaunch.xcconfig`, `Configurations/NexleapLaunchInfo.plist`, `NexleapLaunchBackground.colorset`, the compiled-launch check/script call, and the corresponding accepted guard checksum. Use the exact before evidence or baseline Git object only after checking later changes. Never change only the checksum to hide unrelated drift. Do not reset the entire repository, delete user media or uninstall the App. Other APP118 presentation changes can be reverted independently after reviewing shared call sites and later work.
