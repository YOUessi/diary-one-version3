# APP-ENG-049 — Build 2B simulator gate and signed candidate

Date: 2026-09-03 (Asia/Shanghai). **SIMULATOR GATE PASS / SIGNED CANDIDATE VERIFIED / DEVICE INSTALL AND OWNER ACCEPTANCE NOT CLAIMED HERE.**

Input: APP048 code commit 764275199d538482e311e027d1ec717925e9c3e5, on codex/app-ui-build2. Previous accepted phone rollback remains app-ui-build2a-accepted-20260902 (50ed0d17cb4caafe920683356ffb7a498cdb59e0). This checkpoint does not overwrite that acceptance.

## Delivered scope and unchanged boundaries

Shared real-archive Chapter detail, local original-video inline player and independent Your Story editor/store from APP048, now exercised through actual native UI. The Figma English baseline and APP045 decisions remain authoritative. No persistent draft, new model/API request, Photos scan, phone-container extraction, algorithm/SDK/Firmware change or remote push.

The existing Xcode source-root membership and project guard are unchanged; protected SHA256: 1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e. Consumer and Internal share the implementation; the synthetic test host exists only in Debug Internal and requires both a test flag and a valid UUID. Normal runtime still reads the target's own archive.

## Test-driven corrections after APP048

- Parent day accessibility identifiers no longer overwrite Chapter identifiers.
- Portrait thumbnails now have bounded hit regions and cannot intercept another video's Mute/seek controls. Mute and the native adjustable seek control have >=44 pt hit areas while retaining the 2 pt visual track.
- Poster seeking changes only in-session position; it never prepares audio or starts playback.
- A loaded player layer is retained during resume preparation. Removing it at that transition reproduced a real foreground-resume stall; UI-06 failed and UI-07 passed after correction.
- The native sheet attempt observer resolves the containing modal in its own window, rather than a child controller's unrelated presentation controller. Dirty Cancel and swipe-down now share the same confirmation and exact RAM text.
- Local AV assets explicitly forbid every external-container reference, including local-to-local and local-to-remote references. Driver, duration inspection and thumbnail decoding all use the same constructor.
- Detail route identity is pinned to the exact result/revision/Chapter.

## Evidence

iPhone 16 Pro simulator, iOS 18.3.1, explicit UUID 5533BC47-F129-4D4B-9187-8301DF2AEC4D. Standard = large; enlarged = extra-extra-extra-large. Original enlarged setting restored and verified.

| Evidence | Result |
| --- | --- |
| Final unit suite, rerun after final test-host changes | 59 functions / 70 expanded cases PASS, 0 failed/skipped |
| Core new UI, standard | 6 flows PASS |
| Core new UI, enlarged | 6 flows PASS |
| Supplemental UI, standard | 4 flows PASS |
| Supplemental UI, enlarged | 4 flows PASS |
| Existing consumer UI regression | 4 functions / 5 runs PASS |
| Consumer Release simulator build | PASS |
| Internal signed arm64 device build and strict signature check | PASS |
| Project guard / diff whitespace check | PASS |
| Consumer symbol audit for internal importer, pipeline, App model and test host | NO MATCHES |

The 10 new flows cover real detail navigation, explicit save/edit/discard/remove/relaunch, load/save/remove failures, no persistent drafts, long-text RAM survival through background, manual playback/mute/seek/background/editor pause, poster seeking, explicit replay, corrupt-container local retry and an actually missing generated file.

The six core UI tests passed in the reusable full gate; four later-added test-only scenarios passed separately in both sizes. The final runner now discovers all 10 automatically. Final unit rerun includes the final test host. The unchanged product source was not inferred from a different algorithm build.

Artifacts: this App repository's ignored artifacts/APP-ENG-049 directory, with Unit-final.xcresult; UI-core-standard/XXXL and UI-extra-standard/XXXL result bundles; screenshots-standard and screenshots-extra; signed DiaryOneInternal.app; logs. UI-02 through UI-07 are retained as failure/correction evidence, not hidden as passing tests.

## Reproducible workflow

Run from this App repository:

    bash scripts/test_build2b_simulator.sh <explicit-already-booted-simulator-UUID>

It validates the project guard and exact simulator, uses a unique output directory, builds Internal, tests the actual Internal bundle through the existing consumer UI-test target, checks both text sizes and old UI, records summaries, and restores the original text size with an exit trap. It never selects or installs a phone. It does not change the Xcode scheme to route UI tests.

Unit-02 and UI-01 were configuration failures (unsupported destination arch and no UI tests in Internal scheme); subsequent accepted commands use the UUID-only destination and existing consumer UI-test scheme. UI-02 exposed identifier propagation; UI-04/05 exposed hit testing and swipe handling. One note test originally assumed a cursor insertion position and was corrected to compare the actual exact editor text across Keep Editing.

Initial device build without a team override failed. The verified existing team P34R385KJ5 was supplied as a build setting, not a project-file edit. Cached credentials emitted a nonfatal stale-account warning; the build and signature verification passed. No account/security setting was changed.

## Binary lineage and rollback

Signed candidate SHA256:
- DiaryOneInternal: d26cd261a09d9acc45a08304c1f3a34b193473ae41806182845198ef8460751f
- DiaryOneInternal.debug.dylib: 81320a842a7363587ca1bf891cd122f8ead8f56b2094d75af6e59bdcc70857d3
- Info.plist: bd868e939f1ce86b27521aac8a2ab25791894c5f1d53d55f7e273c9a027fd8cc
- Assets.car: c33de0fad07cf685292c8030413a1215894a2ac8ce968ae3280e549cacd092bf
- Bundle com.nexleap.diaryone.internal; Team P34R385KJ5.

The old signed rollback artifact is in the **planning repo**, not this App repo:
 /Users/gordonhsing/.codex/.chatgpt-projects/g-p-6a3b3f32606481919bf772a198f643d4/Nexleap-Diary-One/artifacts/APP-ENG-042-Closeout/DiaryOneInternal.app

Its binary, debug dylib and Info.plist hashes were reverified against APP042. Existing materials/results use unchanged schemas; YourStories is a separate additive store. Old code ignores that store; a rollback must not delete it. Reinstall only a compatible signed app, with no uninstall/container extraction/data erasure. Code rollback uses a new revert/work branch; never reset shared history or reuse an existing tag.

## Remaining acceptance and global position

This advances Chapter/media/Your Story within the APP025 full internal-beta program. It is not completed Memory/Account/auth, a new live end-to-end API run, hardware integration, real-model quality or Production readiness.

The 34-row coverage matrix is in planning APP049 evidence. Physical original sound/silent-mode/volume, calls/lock/headphone removal, VoiceOver/Reduce Motion/IME and long high-resolution video resource measurements remain open. Representative standard screenshots were checked against Figma: D1 layout, English copy, entry/editor/confirmation/media states are preserved. Native Back chrome and unchanged tertiary/helper contrast remain explicit review items, not a pixel-perfect or full-accessibility claim.

Installation/launch and the owner's subsequent checks must be recorded in a new checkpoint. No new accepted-device tag is created at this gate.

