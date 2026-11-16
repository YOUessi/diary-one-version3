# APP105 — Shared V0.2 limits and original BE005 wire input

2026-09-05. `APPROVED OFFLINE CLIENT SLICE / ACCEPTANCE PENDING / NO LIVE OR UI ACTIVATION`.

Input App commit `bc7884dc81df9b969b8b20f2f5a40ffd4656adc2`, rollback tag `app-be004-original-exchange-20260905`; Project input checkpoint `caf681135dbff71256f98d09d9c951d6cdaa6c2f`. Backend sealed commit `4cb36e713a3caec476c8ced15e88a0794099abd1` / `be005-v02-wire-r1` remains read-only.

## Decisions

- Add explicit `diary_one_jobs_draft_v0.2` support using the exact nine-key shared contract; retain V0.1 seven-key fixtures and BE004 four-key refusal. Unknown versions stop before requesting. Never infer compatibility from field count or alias names.
- Limits use raw positive integer tokens up to Int32.max, exact keys, no duplicates/coercion, and the four cross-field inequalities. Distinguish total multipart body, context, manifest, input BLOBs, result, asset/frame counts and queued/active counts. Apply existing smaller local hard limits; do not remove selected assets to fit a limit.
- Persist `profileMaxResultBytes` with immutable authorization. Old V0.1 records without it retain their previous local cap; V0.2 requires an explicit original-profile value. New preflight must match that original value, and result descriptors use the smaller original-profile/local cap. Never overwrite old authorization from current preflight.
- Consume the same sealed positive and 21 raw negative service-info fixtures. Consume BE005 `responses/*.json` as actual once-encoded bytes, not reconstructed envelope mocks. Keep all context, task and result identity unchanged. These are injected in-process responses, not captured HTTP or permission to send media.
- BE005 original-task GET recovery may seed its original durable context, clearly distinct from a new App POST. Separate App request-budget tests may use the public builder with generated synthetic color images; do not weaken protected payload constructors or claim those new inputs were the BE005 execution.
- Add narrow `-text` Git attributes for fixture/schema/JSON-evidence directories, preserving byte hashes across checkouts. Retain original EOF and raw invalid JSON token spellings. Original tags and artifacts are not rewritten.

## Exact inputs and gate

Implementation review identified a rollback hazard before changing the journal: an old Codable reader ignores the new optional result-limit field. New records carrying `profileMaxResultBytes` must therefore use journal schemaVersion 2, including any explicitly capped V0.1 record. Historical V0.1 records without the field retain schemaVersion 1. Validate the schema/field relationship and authorization; old readers already reject schema 2. No old record is rewritten or deleted. This makes the new limit meaningful across rollback rather than relying on ignored fields.

Formal addendum SHA256 `67ed44cf2bd16801a99f7b779118a19e9d0faebc9da6df51c69a2a55dfc08031`; profile `be005_r2_v163_fixture_v1` SHA256 `4c64b0eb3150a0a107a440df607b7be0c13c9bb6eab6ef77091e2233a5c7d7d0`; shared fixture manifest SHA256 `c052d1f1bee86ba86ff81a6b2a1c8495a8e3a62671e4ff562d74a7f171a1ac6b`; BE005 exchange manifest SHA256 `6b7fc4e6c31bf348d00edc7031cdc18eb62bb22977c14e6882e8067268e1afe9`.

`scripts/check_be005_fixture_provenance.py` verifies the 126 copied JSON resources without opening a backend checkout, JPEGs or multipart bodies. Normal job-recovery validation runs both original BE004 and new BE005 provenance gates, full unit tests, Consumer Release and the Xcode project guard. Independent review checks source/profile/raw-byte and saved-identity boundaries before acceptance.

No phone, album/container/desktop media, real network/listener, credentials, paid models, deployment, installation, Figma, SDK or other workstream edits. Package rediscovery, dates, UI composition and complete Beta remain later checkpoints. Final acceptance, failures, code/tag and private App remote confirmation belong to APP106. Rollback uses a separate checkout and preserves original logs/user data; code rollback does not undo a remote job.
