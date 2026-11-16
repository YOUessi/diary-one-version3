# Nexleap-1029 — Device / Account implementation receipt

Date: 2026-10-29. Scope: native SwiftUI in the isolated Nexleap-1029 checkout. The original 1023 checkout and Figma history are unchanged.

## Design evidence

File: `wAN41az3LOhcp2Jb1peZqv` (the Nexleap-1029 copy). Read fresh design contexts and screenshots:

| Surface | Figma node | Evidence |
|---|---|---|
| Device disconnected | 2541:16613 | `design-1029/context-2541-16613.txt` |
| Account composition | 2541:15669 | `design-1029/context-2541-15669.txt` |
| Left physical dial sheet | 8239:30763 | `design-1029/context-8239-30763.txt` |
| Storage plans | 8243:31166 | `design-1029/context-8243-31166.txt` |
| Memory preferences | 2541:16182 | `design-1029/context-2541-16182.txt` |

The two storage icons are exact downloaded Figma SVG assets, saved in the asset catalog and rendered as theme-aware templates. No external image URL is used at runtime.

## Implemented surface changes

- Device keeps the clean 190 pt product rendering and centered connection/battery row. Connection label and icon share success/warning/danger color; unknown battery is not zero.
- Removed the duplicated gear and Settings entry. No product callout lines were introduced.
- Recordings card uses the restrained 17 pt title / 14 pt description / 14 pt action scale. Its text, action and lower content share the 16 pt inset axis.
- Device and Cloud storage are compact side-by-side status readings. Icons establish the leading axis; tracks are 2 pt high. Unknown measurements display `— / —`, never fake capacity. The demo library may explicitly show the 12.4 / 60 GB cloud fixture.
- Automatic capture is followed by the Left Dial entry. A native bottom sheet exposes Photo, 15 seconds, 30 seconds, and one Long video slot with a 2/5-minute selector. Native presentation supports dismissal and saved/unsaved behavior; unsaved close or swipe asks before discarding. Large text can expand to a large sheet.
- Firmware appears as a small footer. The explicitly injected DEBUG hardware preview shows sample 1.0.3; normal unconnected state shows `—`. Firmware update availability is not fabricated.
- Account retains the existing horizontal identity card, avatar editing, long-press internal tools and explicit profile save behavior. The lower navigation is Storage plan → App settings → Privacy & Data → Help & Feedback → About → Log out. Removed footer branding. Dividers remain on the same inset content axis.
- App settings include Notifications, Language, Appearance and Photo watermark. Existing theme/language/privacy/help interiors retain native back handling.
- Memory preferences are tag-first: bilingual search, wrapping 44 pt interest targets, explicit Save, unsaved-back confirmation. Natural-language Add only appears after a nonempty search has no catalog match. Existing authored notes remain accessible and editable in Saved preferences.
- Storage plans show 60 GB free, 500 GB US$5/month, 1 TB US$8/month. Tapping opens a plan preview. No purchase, receipt or entitlement is simulated as real.

## Integration boundary / backend and firmware handoff

| Frontend input or output | Current owner / behavior | Required integration |
|---|---|---|
| Connection, battery, charging | Existing `DeviceIdentityPresentation`; normal state is disconnected | Device telemetry. Only explicit DEBUG preview exposes tap-to-cycle; production must have no tap state mutation. |
| Storage used/total | `NexleapStorageReading`, optional validated numeric values | Device capacity must come from hardware; cloud capacity and usage must come from authorized account quota. Unknown ≠ zero. Backend must agree units and precision; catalog GB does not define transport bytes. |
| Automatic capture | Existing `LocalDevicePreferences.automaticCaptureKey` | Saved desired choice must remain distinct from pending/applied/failed device acknowledgment. No hardware command is sent by this build. |
| Physical left dial | Four `NexleapCaptureMode` positions; Photo initial; up 20° advances, down reverses, wrap around | Firmware is authoritative for physical rotation and active mode. App configures mapping only. `NexleapDialPreferences.longVideoSecondsKey` saves 120 or 300; swapping long duration must never add a fifth position. |
| Firmware | Unknown or explicitly injected fixture | Backend/firmware provides installed version, update availability, progress and signed update policy. No update is started here. |
| Interest selection | Stable catalog IDs plus separately preserved custom notes; explicit local save | Backend owns interest catalog/version, account persistence and any processing-policy effect. A saved preference is not a regeneration request and does not automatically upload notes. |
| Storage plan selection | Catalog and plan preview | Backend/App Store commerce owns localized price/product IDs, purchase, entitlement, restore, renewal/cancellation, grace/over-quota rules. These remain unimplemented. Confirmed display prices are not tax/renewal-policy definitions. |
| Photo watermark | `LocalPhotoWatermarkPreferences.enabledKey` = `nexleap.export.localChoice.v1.photoWatermarkEnabled` | Share/export layer reads this bool for derived photo exports only. Originals remain unchanged. The local preview fallback is **off**; this is not a confirmed production default. Video watermark policy is not implicitly changed. |

Cloud upload is not authorized by clicking a preference, choosing a plan, toggling automatic capture or browsing a demo. No new network adapter is added here.

## Persistence and rollback

The existing preference record originally held schema v1 authored notes. Interest selection is schema v2 with mandatory `interestIDs`; notes retain their original UUID, title and statement. Existing v1 records are read without change. The first explicit interest save copies an existing v1 file once to `memory-preferences.pre-1029-v1.json` before atomic migration. A failed write preserves the current record and visible selection.

Old App builds reject v2 rather than silently rewriting it and losing new choices. For a data rollback, preserve the v2 file, then restore the recorded v1 backup. Profile, media, original recordings, display and notification records are not migrated by this work. Runtime preferences are not committed to Git.

Binary-only rollback is non-destructive: the prior implementation checks `schemaVersion == 1` on every read, and every mutation reads successfully before writing. With a v2 record it reports a preference read error and writes nothing. It does not downgrade, delete or recreate that record. Preferences will remain unavailable in the older binary until an explicit data restore is performed. For a full data restore, copy the v2 record aside first; only then copy the one-time v1 backup into its place. Do not uninstall the App or clear the container as a rollback step.

Unknown IDs, malformed/future schema, duplicate IDs, oversize files and symbolic links fail closed. The UI shows an error and keeps prior data. Switching the UI language only changes catalog labels, not saved IDs or user-authored text.

## Validation status

- `swiftc -parse` passed for the changed Swift sources and new tests.
- Added `Nexleap1029SettingsTests`: dial wrap/reverse and long duration values; invalid/unknown storage; confirmed plan catalog; bilingual interest matching; v1→v2 note preservation and one-time backup; failed-save exact-byte preservation.
- Root agent owns the whole-project build, simulator runs, screenshot comparison and final acceptance. Parse success is not a native build or UI-test pass.
- Existing 1023 UI tests expecting the removed gear/Settings route or immediate natural-language Add are superseded by 1029; their old assertions are not product requirements.

### Acceptance follow-up

- Left Dial Save is disabled and visually subdued when the saved duration has not changed. The UI test now asserts this required state.
- First UI run `/private/tmp/Nexleap1029Acceptance-1/ui.log` failed all three settings tests. Each tab tap logged an invalid computed hit point `{-1, -1}`; both Account cases remained on the Device screen, so they did not reach the tested Account controls. The Left Dial case found its row but did not present the sheet after its tap. This run remains a recorded failure.
- **Superseding diagnosis:** the early tests waited only for a tab element to exist, which was possible while the launch cover still blocked interaction. `Nexleap1029HitTest-7` failed the Calendar and Memory tests. With the same application code and an explicit `launch.splash` disappearance expectation added, `Nexleap1029HitTest-8/UI.xcresult` passed both complete flows. This comparison establishes a test-readiness defect in that build. Speculation about hidden UIKit toolbars, zero-radius blur, accessibility grouping or the initial hit-testing flag was not independently established as the original cause and must not be cited as a proven fix.
- All three 1029 UI suites now await the product's launch-cover state rather than sleeping for a guessed duration or substituting coordinate taps. The launch cover itself consumes interaction until it fades; the product tree is not made initially unhittable. Decorative strokes/lines have no hit testing or accessibility role. A temporary DEBUG native-view probe was removed after diagnosis; no diagnostic window introspection ships in the App.
- `Nexleap1029UI-9` passed 7/9 flows. The remaining two were identified from their exported accessibility trees: the Left Dial sheet had opened correctly, but its parent identifier replaced the IDs of Close/Save/the duration picker; the interest screen's parent identifier similarly replaced the bottom Save ID. Explicit outer `.contain` accessibility boundaries now keep the parent screen separate from its controls. Tests still select the original semantic IDs and verify the same product behavior. An additional global `isHittable` wait was tried and then removed: it reported false even for tabs whose semantic tap and destination checks succeeded. Final readiness uses launch-cover disappearance plus actual action/destination assertions. The launch cover has its own accessibility modal container and consumes touches; it does not dynamically hide or disable the underlying navigation tree.

## Explicit remaining decisions / limitations

- Production photo watermark default remains pending. Current local preview false is reversible and deliberately not described as a product rule.
- Actual device storage, cloud usage/entitlement, firmware upgrade service, purchase and preference-to-algorithm propagation are not connected.
- The physical dial event source is not implemented in this frontend. Circular behavior is captured in a tested value model and the explanatory UI.
- This change does not limit real Chapter counts or material counts; those are outside this scope and owned by the output contract.

## Follow-up audit: sign-in, first use, guide, profile, logout

Fresh Figma contexts/screenshots additionally read and archived for sign-in `6013:22498`, email code `6014:22497`, first-use `6014:22538`, guide first/last `6014:22555` / `6014:22661`, profile `2541:16309`, and logout `6017:22974`. The remaining guide pages share the same component layout and existing seven-step content.

- The existing demo identity gateway/controller contract is unchanged: Apple/Google/email are local demonstration routes, no provider call or email is made, and user data is not deleted on logout. APP121 already covers restore, expired/wrong/resend codes, cancel, late responses, expiry and logout failures; these tests were not duplicated.
- Sign-in/setup headings now fit one line at ordinary sizes while accessibility sizes can wrap. Email code typography uses the shared type scale instead of a larger independent font. Terms/privacy links have individual 44 pt targets.
- Guide steps retain their existing meaning and seven-step order. Navigation is clamped to avoid a fast repeated tap exceeding the last page; moving pages resets the scroll position and focuses the new heading for VoiceOver. Reduced Motion uses no transition animation. Existing introduction-complete persistence is unchanged, and Help replay remains available.
- Profile now matches the Figma inline header: back icon and Edit Profile on one row, followed by avatar, Change photo / Remove photo actions, display name and Save. Removed the old redundant email/sign-in block. New UI copy is explicit EN/ZH and uses the established light/dark semantic colors.
- `LocalProfileEditorModel.removeAvatar()` clears only the draft and cancels any in-flight avatar conversion. Late photo completion cannot resurrect a removed avatar. Removing is applied only by Save; discard restores the old avatar. Existing conflict, read/write failure and exact draft preservation remain intact.
- Logout uses the compact sheet type scale, adapts its two actions for large text, and retains a clear “demo” heading without repeating backend terminology in its main paragraph. It still states that media, stories, stars and profile remain on the phone. Busy state blocks repeated logout/dismissal.

Added targeted coverage to `LocalProfileEditorTests` for save/discard of avatar removal and stale photo completion, and one guide-boundary test to `APP121IdentityTests`. Relevant native UI acceptance remains `APP121FlowUITests/testFirstUseGuideLogoutCancelConfirmAndRelaunch`, `testEmailErrorsBackAndChineseDarkFirstUse`, `testFeedbackGuardAndGuideReplay`, and `LocalProfileUITests` (root-run). The old APP121 test expecting a Life search icon is superseded by the confirmed Memory-only search entry and should not be used as a 1029 requirement.

- Connected-preview Sync now uses the same Figma connection/sync action geometry as Connect: 14 pt medium, 44 pt target, full inner width, 10 pt corner radius and 16 pt card inset. The old system-bordered button was visually inconsistent and was replaced without adding actual device sync.

## Native acceptance, 20:21 on 2026-10-29

`/private/tmp/Nexleap1029Acceptance-Final2` completed on iPhone 16 Pro / iOS 18.3.1: 79 unit test definitions passed (11 XCTest plus 68 Swift Testing; parameterization produces 92 device-run entries), and all 9 selected 1029 UI flows passed, with zero failures or skips. `Unit-summary.json` and `UI-summary.json` are the authoritative counts. Build logs, binary identity comparison, full xcresult bundles and the prior failed runs are retained. The 18 exported screenshots are in `/private/tmp/nexleap1029-final2-attachments`; Device, Left Dial, and tag selection were visually reviewed. This establishes the selected native flows only, not backend integration, payment, hardware or iPhone acceptance.

The subsequent incremental gate will rebuild after the media agent's approved watermark/thumbnail repair, then check Chapter/Captured media, retained sign-in/import flows and iPhone SE3 layout. The retained APP121/APP118 test launches use the same explicit launch-cover readiness. The import status placement assertion now compares against the day container rather than the removed duplicated day heading; its above-content requirement is unchanged.

### Incremental media and retained-flow gate

`/private/tmp/Nexleap1029Acceptance-Incremental` rebuilt the approved transparent watermark and explicit cycling poster changes. On iPhone 16 Pro / iOS 18.3.1, all 6 media tests and all 6 selected UI cases passed: Chapter EN/ZH, Captured overlay, seven-page first-use + logout/cancel/relogin/relaunch, Chinese email-error/back path, and the five retained import statuses with their detail entry. The watermark has no rectangular mat in the screenshots; the hidden-navigation status bar still used black text and was handed back for a local contrast treatment rather than a global theme change.

The first SE3 run passed Chapter and Dial but the new search-result assertion used the old demo word `streets`; the current 061 manifest uses `The city, up close` and singular `street`. A literal search correctly had no match. The acceptance query is now `city`, with unchanged requirements to submit, show a matching indexed result, dismiss the keyboard and return to Memory. No stemming or search product rule was added. After all three cases finished, xcodebuild stalled in failure cleanup; its process was ended after more than two minutes, and the incomplete xcresult cannot be used as a finalized artifact. `/private/tmp/Nexleap1029Acceptance-SE3/ui.log` preserves the failed run. The final small-screen gate is recorded separately below when complete.

Calendar month-count copy now has a true singular form (`1 memory day this month`); the Chinese text remains `本月有 1 天留下记忆`. Zero and multiple counts retain the existing plural localized format.

### Final small-screen functional gate

`/private/tmp/Nexleap1029Acceptance-SE3-Final/UI-summary.json` records 4/4 UI cases passed on iPhone SE (3rd generation) / iOS 18.3.1: English Chapter inline media + return to Life/Account, Chinese dark Chapter/story/photo actions, submitted `city` search with a real matching result + keyboard + return, and compact Device / four-slot Dial with unchanged Save disabled. Screenshots are exported to `/private/tmp/nexleap1029-se3-final-attachments`. The Memory cycling thumbnail visibly shows the forward road and the Chapter watermark has no rectangular mat. The narrow layout remains usable with vertical scrolling; it does not force all Device controls into a single small screen.

Visual evidence supersedes the status-bar experiment: the temporary `ChapterStatusBarAppearance` controller-level trait bridge did **not** turn the native status-bar text white in these screenshots. It must not be claimed as a working fix and is being removed by the media owner. No whole-App theme change is justified. The final contrast treatment will retain the system status-bar appearance with only a local, theme-aware safe-area scrim, and will have its own EN/ZH Chapter visual gate rather than rerunning unrelated functional flows.

### Final bounded visual and search gate, 20:48

`/private/tmp/Nexleap1029Acceptance-VisualFinal` rebuilt the final native source after removing the ineffective status-bar bridge. All 13 `MemorySearchPresentationTests` definitions passed (21 parameterized device runs), and all 3 focused SE3 UI flows passed. The final Hero uses the normal system status text with a local theme-aware safe-area scrim: black text over a light treatment in light mode, white over dark in dark mode. Its dimensions, body theme, and return to Life/Account are unchanged. Both themes and the transparent watermark were visually inspected. Scrolled body media keeps the existing system status color; this gate does not claim automatic contrast analysis for every possible user image.

Search display now uses a validated Demo Chapter's canonical tags localized for the selected UI language; the bilingual index is unchanged and remains searchable in either language. Non-demo service/user tags retain their original text. The dedicated parameterized regression verifies both boundaries, and the real submitted-result UI checks show `Citywalk` / `Street life` without a duplicate Chinese alias. The entire existing search presentation suite also passed, including stale responses, source invalidation and user-scope separation. It is now included in `scripts/test_frontend_1029.sh`.

Across these bounded runs, **94 distinct unit test definitions** and **12 distinct UI test definitions** passed; repeated simulator runs are not added to that total. Breakdown: Final2's 79 unit definitions, 2 newly added media definitions in Incremental, and 13 search presentation definitions in VisualFinal. UI coverage is the 9 core 1029 flows plus 2 retained identity flows and 1 five-state import flow. iPhone SE3 additionally exercised 4 of those same UI flows, followed by the 3 focused visual/search rechecks. These counts are not a claim that every existing repository test was run.

The proposed 12-image repository evidence set is mapped with SHA-256 values in `/private/tmp/nexleap1029-recommended-evidence.json`; the root release owner copies it into the final evidence directory. Full raw xcresults remain local. Final `swiftc` parsing/build/test gates and `git diff --check` completed; no temporary native-view probe or status-bar override bridge remains. The simulator lane is released; real-phone install and user acceptance remain separate release-owner steps.
