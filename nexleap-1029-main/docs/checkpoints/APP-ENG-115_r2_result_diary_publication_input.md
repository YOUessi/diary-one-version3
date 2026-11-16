# APP-ENG-115 — R2 research result to existing Diary input

Recorded 2026-09-05 11:48 CST. Status: `INPUT FROZEN / GENERIC OFFLINE PUBLISHER AUTHORIZED / BE008 EXACT RESULT PENDING`.

Project authority is commit `00431041ccb7158cbe67543720eb973091f9ba9c`, tree `d24321dc109c8029409cbc2794558cc103042f44`, local annotated tag `app-eng-115-result-publication-input`, tag object `e027fef200eb9a00cb81f1eacca23b52c346c79d`. App input is the clean, remote-read-back APP114-B acceptance commit `043d7b3a12431e7fed7ad0c93362f4b3eeed0285`, tree `0ebfe0a73052311ce62f0c520f10eefb8215a2ca`.

## Authorized slice

Implement a local-only publisher after the existing `JobRecoveryCoordinator.receivePersistedResult` gate. It may expose only already-validated presentation fields from `X02ResearchAttempt`, bind the Receipt sources to the current `FileRawAssetStore`, require one unchanged `LocalDay`, construct an existing `DiaryDayResult`, and publish idempotently to `FileDiaryArchive`. The existing Diary, Chapter detail, media playback, Your Story and search repositories remain the presentation path.

No consumer UI, Figma, Xcode project, URLSession factory, endpoint/token, Keychain, cloud, listener, worker, model call, phone, real media, migration, delete policy or automatic retry is authorized in this slice. BE008's original result responses will be selected in a later superseding checkpoint before exact cross-repository acceptance.

## Publication invariants

- A result is publishable only after exact Job descriptor and raw-byte integrity, R2 schema/source/profile, manifest, provider/model and current-source validation.
- The deterministic Diary result identity derives from the admitted result bytes/attempt identity. Repeating publication or reopening returns the already saved identical result and never appends a second result or starts external work.
- Receipt sources must still match the current ledger and all belong to one day. The model, server time and current date never choose the Diary day.
- The publisher keeps title, story, time label, tags, hero, selected-media order and local original-asset references. Evidence JPEGs never become consumer originals.
- `PIPELINE_BLOCKED` and partial unresolved output publish no curated Diary content. A complete `EMPTY_DAY` remains a valid zero-content result.
- Research storage and Diary publication remain distinct. A crash after research storage but before Diary publication must be safely resumable.
- Existing user stories are not rewritten, merged into the model result or uploaded.

## Verification

Add focused synthetic tests for Chapter/Highlight/Empty/Blocked mapping, duplicate publish, reopen, source deletion/mutation, cross-day sources and invalid visible-media references. Run the full internal suite, Consumer Release, BE004/BE005 provenance and Xcode project guard. Save input, implementation and acceptance separately; retain failures without weakening fixtures.

Rollback uses this input or APP114-B in a separate worktree, or a scoped revert. Never hard-reset the shared checkout, uninstall the phone App, or delete App-container data to simulate idempotency.
