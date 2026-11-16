# Nexleap-1029 Chapter / media implementation

Status: implemented in the isolated native checkout; root-run simulator build, interaction screenshots and physical-device checks must be appended before release. Static parsing and asset hash checks passed. This document does not claim backend integration or hardware capture.

## Design baseline and source

- Figma file `wAN41az3LOhcp2Jb1peZqv`; Chapter `2541:15493`, material actions `8323:33378`, Live example `8325:22852`.
- Exact fetched context is retained under `docs/design-1029/context-chapter-{1,2,3}.txt`.
- UI-DEV-057 S03/S26 supersede all older hard-coded counts. Hero is independent of body materials. `ForEach(detail.media)` has no truncation or padding.
- UI-DEV-061 is the only active POV media pack: hiking, cycling and revised busy-street Citywalk. Rejected DifferentWay, unavailable gardening/sea-fishing, old personal Folder 1, dogs and soccer are not bundled.

## Implemented behavior

- Real and demo Chapter results use one shared layout with injected repository/notes. Hero extends to the top, 2-second local silent hero from the fixture, light/dark fade; no Back to Diary text or extra Chapter share action.
- Title 26 pt semibold; body 15 pt; caption 12 pt; margins 20 pt; tags remain visible. My story is editable and collapses after five lines using the existing persistent editor.
- Body card crop is 3:4; the underlying 9:16 file remains intact. Photos stay static. Live is explicitly typed, carries a LIVE badge, plays silently only while visible/active, and never creates an audio session. The page elects one most-visible loop. A manual video suspends the loops.
- Manual video plays inline on deliberate tap, with pause/replay, seek, mute when an audio track exists, and failure/retry state. The page shares one manual-video driver. No Chapter full-screen viewer is presented.
- Chapter viewing overlays use the approved Nexleap one lockup (Hero 86 pt, body 78 pt). They are display layers, never touch targets. Manual video moves the mark above visible playback controls so it does not cover the seek track. These overlays do not imply a watermark burned into shared source video.
- One material corner icon opens the short “This moment” sheet with Share and Save to Photos. The underlying page blurs. Personal notes are never added to share text implicitly.
- Share opens the real system activity sheet. Save uses add-only Photos permission and waits for Photos' result. Cancellation is not reported as successful sharing.
- Raw export preserves source dimensions/bytes. The 3:4 preview never becomes an accidental export crop. Explicit muted-video export removes audio tracks; retained-video export preserves source audio. The source is never modified.
- App photo-watermark switch is consulted for photo export only. Enabled export writes a new full-resolution image with the approved lowercase `one` A artwork. Disabled export copies source bytes. Video/Live burn-in and production default remain undecided. A preview watermark is not proof of file burn-in.
- The approved product wordmark is exported unchanged from current Figma components 8379:700 / 8379:715 (055 A). The old local SVG-rendered PNG was visually invalid and was not retained; native luminance-to-alpha removes the original raster mat while preserving the approved glyph pixels, and works independently of SwiftUI blend-group placement. The latest 44 pt play artwork was downloaded from the Chapter design context; dynamic scenes are fixture data, not screenshot-derived assets.
- Chapter feedback is saved locally in its own store; the sheet explicitly says nothing is sent to the algorithm. Real feedback delivery is still a backend adapter responsibility.

## Demonstration content and provenance

`DiaryOneProductUI/Resources/NexleapDemoMedia1029.bundle` contains the public-source demo media and full provenance manifest. It is separate from old private `NexleapDemoMedia.bundle` and from every user import/archive.

The three Chapters are staged on one explicit demonstration day, 2026-08-16, at 09:20 / 13:40 / 17:10. These times and date are presentation fixtures, not EXIF or GPS facts. The 30-second Recap is prebuilt from the three ten-second video examples in that same staged day. It is not an algorithm-generated result and is not automatically produced by the frontend.

Each Chapter has two 3-second Live clips, two photos and one ten-second explicit video, plus a separate 2-second hero. This is only the chosen demonstration composition, not a product limit. All primary scenes are 1080×1920, no upscale; Recap is 720×1280. The supplied derivatives have no audio; controls do not pretend they have sound.

The source scenes support forward first-person visual examples. Their actual camera mount and Nexleap hardware capture are unverified, as recorded in the manifest. Only the three video samples are deliberately designated `manual-demo-fixture` for Captured by me; imported or frame-extracted photos are not automatically declared manual captures.

No long-term Lifestyle is inferred from these three samples. Backend/algorithm must supply real cross-date series, metrics and evidence.

## Models and APIs

- `MemoryMediaVM.presentationKind`: photo / live / video / unspecified. Independent from source kind and manual capture provenance.
- Optional `posterURL`, `durationSeconds`, `hasAudio`; unknown audio is distinct from false. Existing initializers remain compatible.
- `DemoVideoPlayer(url:, pageActive:, initialMuted:, muted:)` accepts an optional external mute binding so recap preview and export use the same choice.
- `DemoExportService.export(_:muted:)` returns a temporary file; it does not upload or save to Photos implicitly.
- `DemoExportService.saveToPhotos(_:kind:)` performs explicit add-only save with true success/failure.
- `DemoShareRequest.initialOriginalAudio` plus optional silent counterpart preserves the earlier recap integration surface.
- Demo IDs use `demo1029-pov-061-v1`, with isolated search scope. Old notes and stars are not deleted.

## Verification recorded so far

- Swift syntax parse passed for all owned Swift sources and the new tests.
- All 18 primary assets match the approved UI-DEV-061 SHA-256 values; every referenced poster exists.
- `docs/design-1029/media-package-verification.json` records sizes, source dimensions and hashes. The prebuilt Recap is 30 seconds and silent.
- New `Nexleap1029MediaTests` checks packaged assets/types/playability/durations, loop election and Recap.
- New `Nexleap1029ChapterUITests` checks inline playback, short Share/Save sheet, no Chapter viewer, and Chinese My story editing.
- First integrated UI pass (2026-10-29) reached Chapter and saved Chinese-page My story, but failed the Chapter assertions because container accessibility IDs overrode child control IDs. Corrected the implementation by removing enclosing screen/material IDs, isolating Live status semantics from its retry action, and retaining unique Back / Play / Share IDs. Added full 44 pt content shapes to the small visible icons. This is a concrete runtime-discovered accessibility defect, not a relaxed test expectation; rerun remains owned by the root agent.
- Second integrated UI pass: English inline playback / pause / compact Share+Save / return passed. The Chinese test did not enter Chapter; its title assertion accidentally matched the Life card. The failure hierarchy contains no note.add, note.edit or Chapter back button, so it is not evidence of leaked notes. Added an explicit navigation assertion plus a separate session isolation regression that writes notes/stars in A, proves B stays empty, and proves reopening A retains its own data.
- Screenshot QA after UI2 found the action sheet too tall (about 304 pt total versus the 240 pt Figma frame), an oversized system slider thumb, and missing preview marks. Corrected the resting sheet to a 206 pt detent plus the 34 pt iPhone safe area, 52 pt action rows with aligned icon/text insets, 2 pt seek track within a 44 pt accessible control, matching 32 pt Back/Star visuals, and approved preview marks. Hero now follows the 284:393 Figma proportion with both top readability and lower page-color fades. Root-level white status-bar clipping remains a separate host-layout fix; this change does not hide it with negative offsets. New rendering still requires the next unified screenshot pass.
- Old APP120 media tests describe the superseded private 20-video / six-Chapter / Aha fixture. They are historical acceptance evidence, not the 1029 inventory specification.

## Remaining integration boundaries

Remote playable/export resources still require a backend-owned authenticated local download/cache adapter; the current driver intentionally accepts local files only. Product-owned remote retries must not accidentally activate uploads or recover old cloud jobs. Real captures, consent, ordering, cardinality, recap eligibility, account scoping, retention and Lifestyle calculations remain service responsibilities; see the main backend handoff.

## UI9 corrective verification

- The Captured cycling thumbnail appeared solid green when requesting three AV thumbnails together. Its approved JPEG poster is present and visually correct. Added optional `CapturedItemVM.poster` and carried it through the source tile and expanded viewer. Playback/export still receives the original MP4; no still image substitutes for video.
- The source MP4 is 1080×1920 H.264 High / yuv420p / 30 fps / 10 seconds. FFmpeg confirms real variation in its first four frames. A read-only macOS AVFoundation diagnostic decoded varied frames at requested 0, 0.5, 2 and 9 seconds. The sandboxed native diagnostic could not access the decoder even for a known-good Citywalk control; the normal-permission diagnostic succeeded. No media re-encode was necessary based on this evidence. iOS native-frame regression now samples exact 0, 2 and 9 seconds and rejects a uniform decoded frame.
- The Figma white raster was confirmed to contain an opaque black mat under Nexleap, while `one` already had transparency. `CIMaskToAlpha` creates true transparency from that unchanged source. Native validation produced 32,344 transparent pixels and 19,065 ink pixels in the 600×93 source, with corner alpha zero. Added a packaged-artwork alpha regression. Source files and their provenance hashes remain unchanged.
- Added only a Chapter-local `.toolbarColorScheme(.dark, for: .navigationBar)` to request light status-bar content. No global appearance, swizzle, forced full-page dark mode, or negative positioning. Whether the hidden navigation bar honors that request must be verified on the next screenshot pass.

## Local status-bar contrast follow-up

The next native screenshot confirmed that `.toolbarColorScheme(.dark)` does not affect this hidden navigation bar. Replaced that ineffective modifier with `ChapterStatusBarAppearance`, a noninteractive child controller that uses only public UIKit containment. It stores the current navigation top controller's original interface style, requests a dark trait for that controller so the system status bar can use light content over media, and restores the prior style when leaving. SwiftUI Chapter content, backgrounds and sheets retain the user's original color scheme. No window/root/global appearance changes or runtime method replacement are used. Actual light text plus unchanged light-page surfaces and return-to-Life restoration are acceptance requirements; compilation alone does not establish success.

### Final correction: local image contrast, no status-bar override

The SE3 native screenshots proved the trait bridge was also ineffective: the Hero and scrolled body still used black status text. The bridge and its scheme-freezing workaround were removed entirely. They are described above only as an unsuccessful historical attempt, not retained architecture.

The final implementation preserves the system status-bar color and changes only the Hero's existing top image overlay. Light appearance uses white at 82% opacity through the device's status safe area, followed by a 24 pt fade to transparent. Dark appearance uses black at 56% with the same geometry. The original 100 pt black overlay is replaced, not stacked. Hero height, full-bleed position, source media, controls, lower content fade, page theme and return behavior are unchanged. This provides local contrast without adding a header gap or changing UIKit/global appearances. Native screenshot acceptance is pending the final audit rerun.

Prior to this final local contrast correction, the incremental run passed all six media unit tests and six affected UI tests. Its screenshots confirmed the transparent product mark and approved cycling poster. SE3 passed Chapter and Device/Dial; a stale search test word was updated to the actual current fixture title, without changing product content.

## Final native readback

VisualFinal on iPhone SE 3 passed both Chapter language flows and the targeted search flow. The root and audit inspected the final screenshots: the Hero system status content is readable with the adaptive local overlay; source photo position and light/dark content remain unchanged; transparent wordmark has no black mat; returning to Life/Account preserves appearance. This is not a claim that every arbitrary scrolling photo's status-bar contrast or a physical phone has been exhaustively checked. Final evidence, source identity and remaining integration gates are in `ACCEPTANCE_1029.md`.
