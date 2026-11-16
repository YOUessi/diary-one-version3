# Nexleap-1029 implementation checkpoint

Started: 2026-10-29. Status: FRONTEND ACCEPTANCE COMPLETE — selected native gates passed; phone installation pending connection.

## Inputs and rollback

- Isolated checkout `Nexleap-1029`, branch `codex/nexleap-1029`.
- Source checkpoint: `9d0e000` (APP121 / 1023.41). Original formal project is untouched.
- Authoritative Figma: `wAN41az3LOhcp2Jb1peZqv` (clean 1029 copy). UI-DEV-057 S01–S57 and C01–C20 record accepted rules; current Figma contexts are saved in `docs/design-1029/`.
- Demo media input: UI-DEV-061, three approved POV chapters. Garden and sea fishing have no completed local package and are omitted.
- Implementation does not edit algorithm, firmware, diagnostic SDK, or synced `sources/`.

## Work ownership

1. Root: Life/date/calendar/timeline, Memory/lifestyle, shared tokens, launch, integration, build and acceptance.
2. Device/Account: storage status, physical dial settings, preferences, plan selection and local watermark setting.
3. Chapter/media: inline playback, demonstrator resources, local note/star/feedback preservation and exports.
4. Contracts: backend/algorithm schema, states, responsibilities and unresolved definitions.

## Safety and evidence boundaries

- `NEXLEAP_FRONTEND_REVIEW` stays enabled. Existing cloud jobs must not resume automatically; local import is not upload permission.
- Demo data, account simulation and device preview stay separate from real local archives and user content.
- UI renders service order and unbounded arrays. Demo counts are not product limits.
- Real purchase/device/OTA/account outcomes require service receipts. Do not show simulated outcomes as production success.
- GitHub target: new private `Nexleap-Tech/nexleap-1029`; exclude private legacy Folder 1 footage, credentials, runtime data and build products.
- Phone install follows successful build and acceptance, preserving bundle identity and local data. Never uninstall to update.

## Acceptance plan

Verify the actual newly built Internal binary on iPhone 16 Pro simulator, then small-screen/light-dark/EN-ZH checks. Cover source-aware return, keyboard/tab behavior, calendar empty days, inline playback exclusivity, local import status, draft cancel/save and service-disconnected states. Test contracts and ordering beyond fixture counts. Record failures and untouched integration gates separately.

## Native verification checkpoint — 2026-10-29 evening

- Internal simulator builds and signed iPhone Release build both compile. The signed build is an intermediate artifact until final UI fixes are rebuilt.
- 67 selected tests across 7 suites passed in Acceptance-5, including 6 failure/race date-selection tests. Explicit demo note/star isolation test was subsequently added and requires final rerun.
- Chapter edit/play/pause/action-sheet paths passed in both languages in Acceptance-3 and Acceptance-5.
- Tab navigation and calendar interactions are NOT accepted yet. Acceptance-1 through -6 preserve the failures, including failed experimental container/accessibility changes. Root hit testing is being diagnosed with actual view-tree evidence, not fixed-coordinate bypasses.
- The source checkout remains isolated and the original App stays untouched. No phone install, repository publication, or real-service success is claimed at this checkpoint.
- Phone signing team was verified from Xcode preferences as P34R385KJ5 after a first build used a certificate identity suffix (incorrect as a team ID). Correct-team Release compilation succeeded.

## Superseding checkpoint — Final2 native evidence

- `Nexleap1029Acceptance-Final2`: 79 selected unit tests and all 9 selected UI workflows passed on iPhone 16 Pro, iOS 18.3.1. Unit summary reports 92 executions including parameterized cases; do not misreport this as 92 distinct tests.
- Earlier UI failures and abandoned root-layout/accessibility experiments remain preserved in their evidence directories. The measured comparison used the same App code: tests which tapped before the 2.5-second splash disappeared failed, whereas waiting for actual splash disappearance passed. This does not prove every earlier failure had one root cause. Container identifiers also overwrote child identifiers in two settings sheets; explicit accessibility containment corrected those defects.
- No fixed-coordinate tap bypass, temporary window hit-test probe, or global `isHittable` precondition remains. Readiness is the splash's disappearance; acceptance asserts each destination and outcome.
- After Final2, corrected cycling poster propagation, true-alpha product wordmark, Chapter-local status-bar color request, and singular calendar wording. These changes receive a separate incremental build and relevant tests; Final2 alone is not their evidence.
- Standard authenticated GitHub API readback confirms `Nexleap-Tech/nexleap-1029` exists and is private. No upload is claimed here until publication receipt is appended.
- User will connect the iPhone later. Installation remains pending; no uninstall/data reset is permitted.

## Final local seal

- All selected final gates passed: 94 distinct unit definitions and 12 distinct UI workflows across the recorded batches; SE3 small-screen reruns and last visual fixes passed separately. See `ACCEPTANCE_1029.md` for exact scope and retained limitations.
- The final Release package is archived at `artifacts/releases/nexleap-1029-1029.1/Nexleap.app`, passed strict signature verification, and is linked to the production-source manifest. It preserves Bundle ID and offline frontend-review compilation.
- Production source is frozen; no temporary status-bar controller, hit-test probe or fixed-coordinate test bypass remains.
- Local successful raw evidence lives under `artifacts/qa-1029/`, with selected sanitized screenshots and summaries in version-controlled `docs/evidence-1029/`.
- Publication and physical install are separate receipts; phone connection is still pending.

## Verified private publication - 2026-10-29

Published to https://github.com/Nexleap-Tech/nexleap-1029 (`private=true`).
Release code commit: `09edfd02befc1a7332546a1fb69005f02a7131d2`.
API readback verified remote main matched the local commit. The remote release
tag `nexleap-1029-build-1029.1` resolves to the same commit; the preserved baseline
tag is `baseline-app121-1023.41`. No force push, mirror or unrelated refs were used.

`PUBLICATION_RECEIPT_1029.json` preserves this first publication receipt. A following
documentation-only commit saves the receipt without moving the release tag or
changing the signed package. This section supersedes earlier publication-pending
notes. Physical iPhone installation remains pending the user's later connection.


## Verified phone installation - 2026-10-29

GD iPhone (iPhone 16 Plus, iOS 27.0) was updated in place over USB from 1.1 / 1023.41 to **1.1 / 1029.1**. Installation, version readback and launch succeeded; a subsequent process query confirmed the same launched process remained running. The sealed package passed signature and hash checks. The release tag and production code have not changed.

No uninstall or data-reset command was used; Bundle ID is unchanged. The old Demo-off preference was retained. When the user reported missing samples, a targeted read of the app preference confirmed `NexleapDemo040.enabled=false`. The installed package contains Hiking, Cycling and Citywalk media. The user was directed to Device > Explore demo content, then Life; completion of that toggle has not yet been verified. Private media was not read or uploaded. Full archive/note integrity remains a user-interface acceptance item rather than an inference from successful installation.

This supersedes earlier waiting-for-connection/installation status without rewriting the historical records. Successful installation/launch does not imply exhaustive physical-device UI acceptance or backend integration. See the [phone installation receipt](evidence-1029/PHONE_INSTALL_RECEIPT_1029.json).
