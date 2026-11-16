# APP080 — V04.1 offline contract admission and research journal

Input: APP079, App `2ec8a90fd3aa3d0b16b391a9d63dba3366e34621`; candidate `codex_app_20260904_r1` received and verified in APP078. This document's containing Git commit identifies the implementation; it does not embed its own hash.

## Scope and implementation

- New code is isolated in the existing shared `DiaryOneProductIntegration` group. Xcode project bytes, the V03 client, current UI, legacy archives and note stores are unchanged.
- Two exact pinned contract resources drive the structural checker. It covers all keywords present in those two resources and rejects unsupported schema keywords. This is **not** general Draft 2020-12 certification. Bool/number/null are distinct; string minimum length uses Unicode scalars; original wire bytes are retained separately.
- `prepareRequest` checks Bundle V03, sequential indices, exact caller-provided local UUID set, unique asset/frame/path identities, safe relative path shape, photo/video windows and clip-relative sample roles/times. It does not read a photo, build a bundle, prove source authorization, resolve filesystem symlinks, decode JPEGs or upload anything.
- `verifyFrameBytes` is a separate, side-effect-free hash/size check for supplied bytes. Manifest admission alone does not imply this check was performed or image geometry was verified. The future evidence builder/uploader must call the necessary file/geometry gates.
- Result admission verifies pinned result/contract identity and state-schema constraints, exact session and original-manifest hash, observation/evidence coverage and order, frame ownership, grouped versus selected media, Hero/CORE roles, fact/claim ownership, moment references, outcome visibility and independently derived semantic/delivery/coverage axes.
- `X02ResearchAttempt` is intentionally not `DiaryDayResult`. It has no trusted-day field or automatic publication path. Candidate identity is the **expected offline contract baseline**, not attestation of any remote server build. Fixtures are allowed for this offline path; no live-ready claim is made.
- `FileResearchAttemptStore` writes only a separate `X02ResearchAttemptsV1` journal. Records are versioned and readmitted on reopen. A process-cooperating file lock surrounds compare-and-atomic-write; same local save is harmless, same run with different bytes is a conflict. Corrupt records fail closed without replacement. There is no deletion, latest-day promotion, note reassociation or automatic API retry operation.

## Fixed inputs and reproducibility

[Fixture provenance](../testing/x02_v041_fixture_provenance.json) records all 19 files and their original tar member, byte count and SHA256: 2 interface resources, 8 exact input/output pairs and 1 duration-profile manifest. Each was compared byte-for-byte with the pinned total archive, SHA256 `bba1db3866560fa9c43d7fe1c8153a26551b256644dad26bf4d2fff28e2dde99`.

Only synthetic JSON fixtures and contract text are committed. No JPEG/video, algorithm runtime source, credentials, user story text, database, source tar, test result bundle or installation package is committed. Test fixtures live in the test target and are not consumer App resources. The two App contract resources total about 65 KB; no model or new dependency was added.

## Tests and bounded claims

The simulator gate uses the existing `scripts/test_basic_search_simulator.sh` and unchanged project guard. APP080 in the project repo holds final result counts and compact evidence. Test families include all 8 handoff outcomes, 25 result mutations, 13 input mutations, duration profiles, original-byte binding, non-first Hero, unsupported schema features, local frame hash verification, reopen/conflict/failed write/corrupt record/concurrent writers, and preservation of a seeded legacy archive and saved note across all 8 research outcomes.

Each result-mutation test first admits its valid baseline to avoid a permanently rejecting implementation producing false passes. During development two test-compilation errors (legacy fixture Hero type and a Swift raw-string delimiter) and a wrong `originals_uploaded` type mapping were caught and corrected. The latter caused 13 expanded runs of 6 functions to fail; those failed results are historical diagnostics, not acceptance. Pinned schemas and fixtures were never edited to make tests pass. Aha text uses `story`, its media role is `CORE`, and the S13 marker is `NOT_EXECUTED_IN_WEB_PREVIEW`, as defined by the actual candidate.

## Still required before real integration

- V03 bundle building from authorized local assets and physical evidence verification; no silent conversion stripping local capture metadata.
- Full service-specific perception retry ancestry and remaining audit causal-ledger checks, network/health/build identity admission, secure phone transport and timeout semantics. This slice checks coverage/call/terminal ledgers but is not a full reimplementation of the algorithm's retry audit validator.
- Explicit design/product treatment of sequence-only runs versus trusted-day memories and partial/blocked/empty runs versus last good. No new visible UI or implicit promotion rule is decided here.
- Your Story across algorithm reruns stays tied to its original identity; this new journal does not provide lineage migration. Existing notes are not added to research payloads.
- Actual live algorithm/model quality, English output quality, S13 video production, iPhone testing/installation and Production readiness remain separate gates.
- The full algorithm source tar is still locally duplicated rather than remotely backed up; App's exact interface/fixture subset and implementation can be reconstructed from its own Git checkpoint.

## Rollback

Before UI/network wiring, rollback is code-only to APP076 / `app-memory-home-truth-20260904`. No legacy format was migrated or deleted. New research journals are separate and must be retained when reverting code; code rollback does not erase journal files or recover phone data. Do not uninstall the phone App or copy the photo library as a backup shortcut.
