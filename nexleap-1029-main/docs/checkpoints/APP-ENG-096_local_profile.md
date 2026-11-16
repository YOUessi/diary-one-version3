# APP096 — Local-only profile

Input: APP084 `ac265d694e3c128db4151256e9c32a270062dab3`; clean before this package. Owner decisions and immutable design exports are in Project APP095. Final commit, tag, test receipts and remote verification belong to Project APP096 rather than recursively embedding this commit here.

## Product and privacy boundary

Account / Edit Profile now edits a local nickname and an explicitly chosen avatar. Both commit only on Save; Keep Editing retains in-memory edits and Discard leaves the old record intact. Cancelling a picker does not change the avatar. Unsaved edits do not survive process exit. This is not sign-in: the status reads **Local test profile**. No account, subscription, cloud preference, server identity or generated result depends on this profile.

System Photos picker delivers one selected image file. A bounded ImageIO thumbnail is orientation-corrected, center-cropped and redrawn into a fresh sRGB JPEG, at most 512 pixels per side and 512 KiB. The 64 MiB input limit protects resources. No original copy, Photos-library enumeration, GPS/capture-time extraction, original media import, network request or model call is added. iCloud may download an explicitly selected photo through the system picker; that is not an App upload or a blanket library grant.

`FileLocalProfileStore` keeps one schema-1 `profile.json` per storage namespace, excluded from system backup. The nickname and JPEG are one protected atomic write. Name validation rejects whitespace-only or over-4096-byte UTF-8 input without truncating or normalizing the saved text. A version comparison under a cross-instance file lock prevents stale edits overwriting newer saved data. Missing file alone means initial profile; corrupt, unknown-schema, nonregular or inaccessible files fail closed. Save failure retains the in-memory draft and does not update Account.

## Lifecycle and existing features

Root owns the editor until its route really closes; a system picker or confirmation cover does not deactivate it. Cancellation/generation checks reject late avatar/load callbacks. Saving disables repeated Save and Back. The initial root task owns the first profile read; activation only refreshes an existing snapshot when no read is pending. Initial read failure therefore waits for explicit retry instead of being silently consumed by a duplicate startup read. Later activation may retry a failed refresh of a cached profile. Successful Save invalidates older reads.

Existing Account avatar long press still invokes the internal-tools callback. Editor hides first-level tabs and uses the existing Figma back, fields, typography, spacing and confirmation pattern. Originals `127:1117` and `44:1414` and shared components remain unchanged; APP095 adds scoped editable design copies, not a global design freeze. No Xcode project-file change or data migration is needed.

## Reproducible checks and observed repairs

`bash scripts/test_local_profile_simulator.sh <already-booted-simulator-UUID>` runs all unit tests plus Profile and root navigation at ordinary text size, then Profile at XXXL. It uses UUID-isolated internal test profiles and synthetic image data, never a physical-device container. It restores the previous simulator text size on success/failure and retains result bundles. Separate Consumer Release build is also required. Final measured results are in Project APP096.

Initial integration exposed Swift concurrency closure captures and redundant test `try` warnings; these were corrected. First UI failures exposed a root accessibility identifier being inherited by Back; an explicit containing accessibility element preserves each control's identity. A further failure exposed the duplicate initial/activation read; the lifecycle fix now has deterministic handshake-based regression tests, not a timing delay or weakened assertion. Failed runs remain local diagnostic evidence, not acceptance evidence.

## Remaining gates and rollback

Simulator picker cancellation and synthetic image normalization do not prove actual iPhone photo delivery. The combined device build still needs selected HEIC/rotated/iCloud photo → Save → reopen, cancellation during loading, keyboard/back gestures, force-kill/disk-full behavior, memory use, accessibility-size/VoiceOver checks and owner acceptance. XXXL is not a claim that every accessibility size or existing shared tab layout is visually accepted.

This package is not installed on the phone, not a full internal Beta and not a cloud/algorithm acceptance. Other Account entries retain their previous implementation boundaries. APP084's tag remains the preceding code rollback point; returning to older code without uninstalling ignores the additive LocalProfile file and preserves existing Diary, Your Story and import schemas. Code rollback does not restore a history of private avatars: only the current saved profile is retained. Do not clear the app or extract a phone container as a backup.
