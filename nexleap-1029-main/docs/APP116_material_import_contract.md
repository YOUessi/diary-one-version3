# APP116 — Explicit local material import

Input: Owner request dated 2026-10-23; Device page bottom entry `导入素材（测试）`. This document describes the import slice only, not completion of the 1023 frontend.

## Integration surface

- Internal-only `InternalMaterialImportView(model:blocksLibraryChanges:isChinese:)`.
- The shared Device screen receives a presentation callback; it must not import Photos or cloud services itself.
- `DiaryOneAppModel.importPhotos` remains the Photos path. `importFiles` handles only URLs returned from an explicit Files selection.
- `lastImportOutcome` records an actual committed receipt, cancellation, or failure. Do not infer cancellation from a late task flag after a successful commit.
- Both inputs retain the existing 150-item selection ceiling, atomic batch commit, byte-hash duplicate suppression, metadata provenance, and current namespace.
- File providers may download the selected item from iCloud Drive to satisfy the user's selection. This is not an upload by Nexleap.

## Privacy and ownership

- No library enumeration, automatic import, background upload, generation or cloud submission is part of this sheet.
- Files are copied under a security-scoped selection. External originals are never moved/deleted. Directory, symlink, remote-URL and invalid-media selections fail the complete batch.
- A saved cloud pipeline preference does not trigger submission after import.
- Photos metadata lookup remains restricted to the exact PhotosPicker item identifier and already-authorized access. No new Photos authorization request is introduced.
- Both Internal Photos pickers request the current representation to reduce conversion-related metadata loss. Selected-item Photos lookup may supply creation time; it never supplies GPS. Location comes only from the transferred file, so removing location in the system picker is respected even if broader library access was granted previously. Missing location remains unknown, not a claim that the user explicitly removed it.
- Only EXIF `DateTimeOriginal` can supply embedded photo capture time, paired with its corresponding original UTC offset. `DateTimeDigitized` (scanning/digitization) and TIFF `DateTime` (modification) never substitute for capture time; their offsets cannot be borrowed. Missing offset remains explicitly marked as device-time-zone fallback and must not be promoted to a trustworthy UTC capture instant by downstream interfaces. Invalid dates/coordinates are rejected as metadata, not fabricated. South/west references and below-sea-level altitude are retained correctly.
- When the selected Photos asset supplies the accepted absolute instant, an embedded offset is retained only if the embedded instant agrees within one second (the explicit whole-second metadata precision tolerance). Otherwise the original zone is unknown and the existing device-zone fallback is marked as such; it is not a claim about the capture location or zone.
- QuickTime camera creation-date identifiers and common creation-date metadata are both inspected. A UTF-8 ISO-8601 creation string with an explicit offset can supply an absolute instant even when AVFoundation exposes no `dateValue`. A dateValue/string conflict keeps the absolute dateValue but discards the unpaired offset. A dateValue without an original offset does not establish original civil wall time; the draft handoff must retain that uncertainty.
- `LOCAL_FILE_TEST` is truthful Files provenance. It is not `PHOTO_LIBRARY_TEST`, manual wearable capture or automatic wearable capture. Existing cloud/research source guards remain unchanged and reject it.

## Capture metadata handoff draft (Owner addition, 2026-10-23)

The Owner explicitly requires capture time and geographic metadata for later ordering and clustering, while confirming backend/algorithm integration is not active. Local import is real; lack of backend integration does not turn a successful local copy into a simulated success. The sheet shows counts of newly imported items with time/location. It does not claim those items have been published into Diary/Memory.

`DiaryOneInternal/ImportMetadataPreview.swift` is a local, transport-free integration seam with contract ID `nexleap.import-metadata.draft.v1` and `integration_status=not_integrated`. It is **not** the accepted R2/X02 request body. No endpoint, request builder, automatic submission, Photos identifier or local path is exposed.

| Field | Meaning / unknown policy |
| --- | --- |
| `asset_id`, `source`, `original_sha256`, `original_bytes` | Identity and exact-original provenance. Files and Photos remain distinct. |
| `capture.instant_utc` | Trusted absolute capture instant only. Import fallback and unzoned embedded time produce null. Photos creation date can provide an absolute instant. |
| `capture.local_date_time` | Recover original photo wall time with provenance; zoned file video can carry it. Do not reconstruct an unzoned video's original wall time from current-device timezone. |
| `capture.utc_offset_minutes` | Original embedded offset only; unknown remains null. The draft conservatively does not combine Photos-adjusted time with file offset. |
| `capture.source`, `capture.time_zone_source` | Evidence/source, not a promise that every metadata field is reliable. |
| `imported_at`, `selection_order` | Intake bookkeeping, never capture chronology. |
| `location`, `coordinate_system` | Available transferred-file coordinates with provenance, or null if absent. The existing location record does not retain geodetic datum, so `coordinate_system` remains explicitly null even when coordinates exist; it must not silently assert WGS84 or convert to GCJ-02. A future accepted mapping must verify datum from the original metadata/source contract. No current location or reverse-geocoded address is invented. |
| `kind`, `duration_seconds`, `pixel_width`, `pixel_height` | Media facts; unknown values remain null. |

Frontend/07/05 must accept a versioned mapping before transport. 05 must own timezone-unknown ordering, equal-time ordering and clustering policy; this frontend task does not silently decide those algorithms. A missing timestamp must not be disguised as a current-day captured event. Existing legacy local-day fallback remains an internal ledger field, **not** accepted backend chronology.

Metadata availability is conditional: the source must contain it and the selected representation must expose it. Respect location removed in the system picker. No new full-library permission or location permission is requested. These rules apply to explicit selections only.

The draft's current runtime caller maps only a **newly committed import receipt**, not arbitrary historical ledger entries. The old `embeddedMetadata` enum did not distinguish original exposure from TIFF/digitization fallback. This fix does not retroactively prove older rows are capture-correct. A future bulk handoff of legacy assets must re-read original metadata, accept its provenance and null policy, and record any migration explicitly; it must not bulk-encode old rows as verified chronology. No old records are silently rewritten in this UI change.

## Data compatibility and rollback

The raw ledger schema envelope remains V2. Existing values continue to decode. Adding `LOCAL_FILE_TEST` is forward-data-incompatible with binaries whose strict source enum predates APP116. This is tested explicitly.

Before each accepted Files batch commits, `FileRawAssetStore` must durably write:

`RawAssets/compatibility-receipts/APP116-<import transaction UUID>.json`

The receipt contains exact prior ledger bytes and their SHA-256, whether that ledger existed, introduced source, and explicit `containsMediaBackup=false` / `legacyBinaryCanReadNewSource=false`. A receipt write failure prevents import commit. This is a ledger-only diagnostic checkpoint, **not** a complete recoverable media backup. It contains local metadata, is excluded from OS backup, and is never uploaded by this feature. It deliberately does not retain hidden extra copies of media that a later deletion would otherwise leave behind.

Do not install a pre-APP116 binary over a store containing Files imports. Revert frontend changes using an APP116-compatible build while preserving the new source decoder. Do not replace the active ledger with an older receipt: that would hide later Photos/Files imports and is not an authorized rollback. A full binary/data downgrade requires a separately approved, verified export/restore workflow preserving all current media and records. No such downgrade or real-user-data import occurred in this development slice.

## Tests and evidence boundary

`APP116MaterialImportTests` covers selected-files-only copying, duplicate suppression, whole-batch failure, directories/symlinks/remote URLs, count/empty/cancel guards, legacy/new source decoding, explicit old-binary incompatibility, cloud research rejection, no automatic generation with saved cloud mode, compatibility receipt bytes/hash and receipt-write failure. Deterministic cancellation tests also cancel inside the final progress callback and before entering the store actor's commit transaction; neither may produce an accepted ledger. Photos and Files paths both re-check cancellation after the final awaited progress callback. Once the atomic media move starts, the transaction finishes and reports its actual commit receipt rather than incorrectly claiming cancellation.

Additional metadata tests cover the one-second pairing boundary, string-only QuickTime ISO-8601 dates (including fractional seconds and offset absence), and a real local MOV produced by AVAssetWriter with synthetic pixels, creation time and location. This is a parser fixture, not a real-device camera or algorithm-quality test.

Fixture correction after the first central metadata test run: ImageIO's JPEG writer was independently checked with synthetic images. Requested latitude `32 / X` reads back as `32 / N`; longitude `181 / E` reads back as `180 / E`. Such output is not an invalid-GPS fixture anymore. The real-file rejection test now explicitly verifies that the encoded JPEG retains latitude `91` and the invalid `2026:02:31` date before importing it. Invalid/missing direction, negative magnitude, out-of-range longitude and NaN rejection are separately tested against the exact metadata dictionary, bypassing writer normalization. Production coordinate validation was not relaxed. The readback used only generated 32×48 JPEG pixels, no user photos.

Final independent review added two further regression methods: actual JPEG files containing digitization-only or modification-only dates must produce null draft capture fields; exact metadata dictionaries verify missing/invalid original dates never fall back to unrelated dates, and a valid original date uses only its own offset. This correction deliberately prefers an unknown capture time to a false chronology.

At initial implementation, Swift syntax parse and Xcode project guard pass. Native compilation, actual test execution, system Photos/Files picker interaction and iPhone behavior require separate recorded verification; source presence is not evidence those passed.

### Recorded verification update — 2026-10-23

The initial boundary above is retained as history. Central Unit4 passed 432 tests and UI5 passed 8 tests on iPhone 16 Pro / iOS Simulator 18.3.1; both simulator Release schemes also built successfully. Real system pickers opened and cancelled; synthetic JPEG/MOV metadata and local-copy behavior were executed. Real-iPhone selected-media metadata acceptance and backend integration remain pending. See [APP116 acceptance](APP116_acceptance_2026-10-23.md) for exact scope, earlier failures, evidence locations and rollback requirements.

Final freeze supersedes that intermediate count: Unit6 passed **435**, UI6 passed **8**, both simulator Release schemes exited 0 after the final capture-date/datum corrections. The three additional test methods cover digitization/TIFF rejection and explicit unknown coordinate datum. No source changes followed this final run; subsequent edits are acceptance documentation only.
