# APP082 — Local V03 evidence package

Input: APP080 `d91d8f5d50e6d740bd3a1bfa51a26c4f22040348`; scope and Owner continuation are recorded in Project APP081. This document accompanies the implementation commit; final verification and remote references are recorded in Project APP082.

## Position in the pipeline

An explicit ordered list of committed `PHOTO_LIBRARY_TEST` IDs is looked up in the existing local library. The new builder stages one original at a time after streaming size/SHA256 verification, decodes pixels, applies the fixed portrait evidence normalization and creates a separate `ResearchEvidenceV03` package. It then passes the manifest to APP080 and verifies every generated JPEG. The package contains only `bundle.json` and its declared frames.

This is not the old V02 builder with its version string changed. V03 has `sequence_index`, no cross-asset timeline offsets, no capture date/local day/GPS, and a fixed `TEST_DAY_NO_TIMEZONE` marker. The local library retains its original metadata. JPEG pixels are re-encoded into sRGB; only ImageIO-generated color-space/dimension EXIF is allowed, not original EXIF/date/GPS/IPTC. No original filename, photo-library ID or hardware identifier is copied into the wire payload. Original hash, byte count, decoded dimensions, extension and duration are contract-required fields, not uploaded original bytes.

## Safety and compatibility

- New `ResearchEvidenceIO` uses bounded streaming reads and descriptor-relative component opens without following links; only single-link regular files are accepted. It verifies source bytes before rendering. This is protection within the App-owned storage model, not a claim of resistance to a compromised process or hostile concurrent replacement of trusted ancestors.
- `stageResearchOriginal` is an additive local Store method. Existing import, deletion, ledger schema, V02 builder, result store and UI behavior are unchanged. No Photos enumeration or arbitrary external-media URL entry point is added.
- Each invocation owns a UUID draft. It never sweeps another invocation's drafts or an old committed package. Completed payloads move into their own directory only after validation. Best-effort cleanup removes only the current draft; force-kill/disk-failure orphan cleanup remains a future recovery concern and must not delete active work.
- `checkedPayload` requires the same ordered selection and current unchanged ledger membership, compares the exact original manifest bytes, rejects extra/missing files, verifies frame hashes, JPEG format/complete decode, geometry and metadata, and returns only checked bytes. Future transport must consume those bytes, not re-open paths or recursively zip a directory.
- A checked byte snapshot is not a cloud authorization, nor does it revoke bytes already handed to a future sender. Wiring must separately handle consent/destination, cancellation and selection revision at dispatch. Restoring a trusted package handle after process restart is also a later lifecycle integration task.
- Default injectable internal budgets are 200 selected assets, 512 MiB per staged original, 1,200 frames and 64 MiB total outgoing bytes. These are test safeguards, not final product quantity/duration limits. They do not claim large-library performance acceptance. No models or new dependencies are included.
- Video frames follow the existing pure duration-window plan: 3/4/8/12 frames with 1/2/4/6 windows. Actual decoded times must be finite, within the clip and strictly increasing; no fabricated fallback time is emitted.

## Tests and known limits

Tests generate their own geometric JPEGs and short low-resolution videos, including orientation and sensitive-metadata fixtures. They exercise all window tiers, explicit order, unchanged raw ledger, ID/source rejection, paths/links/hard links, file integrity/decode failure, byte/frame/asset budgets, pre-start cancellation, independent concurrent builders, late partial-build failure preserving an old package, and send-time mutation/deletion checks. Mid-decoder cancellation latency, force-kill recovery, disk-full cleanup, real HEIC/HDR/VFR/slow-motion media, large batches and device performance remain separate gates.

The first 42-case run had 18 failures: the new JPEG gate rejected ImageIO's automatically generated technical EXIF. A local ImageIO probe showed only ColorSpace/PixelXDimension/PixelYDimension in that dictionary. The rule was narrowed to those technical keys while continuing to reject source metadata. The second 42-case run passed. Final full-regression counts and retained failure/success evidence belong to Project APP082, not to this development-history count.

No phone installation, user-media access, model request, service deployment, Figma change or new visible UI flow was performed. The algorithm source tar remains the pinned APP078 local handoff; this App package does not close its separate off-machine backup gap. APP076's large-text visual issue remains open.

## Rollback

Return code to APP080's independent branch/tag without uninstalling the phone App or deleting library/diary/note data. Keep any research packages for deliberate review; neither rollback nor an empty/failed research result authorizes removal of old memories. Existing schemas and the guarded Xcode project are unchanged.
