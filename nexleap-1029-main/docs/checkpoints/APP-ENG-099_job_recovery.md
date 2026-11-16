# APP099 — Recover the original cloud job without resubmission

Input App commit: `5887f72bd28b1ad35a268f12471a99cfd1e63000` (APP096). Input contract: Project BE001 `a2de53b98eaa376e0653e2e469bac9a310808138`, contract SHA256 `95a0f3e8c98e38f2da2ac4a25b56ff816c980029ec3242169c80f79ce44a5694`. Scope and owner version decision are Project APP097/APP098. Final code commit, tag, measured test receipts and publication state are recorded in Project APP099, not recursively embedded here.

## Position in the end-to-end product

This is the offline-testable submission/recovery use case between a checked local evidence package and a separately stored research result. It is **not yet constructed by the App factory or called by the UI**. No screen, Figma design, picker permission, phone installation, real cloud configuration, account, server, or model call changes in this slice. The current Diary generation path remains unchanged.

APP098 accepts a recent runnable algorithm snapshot without waiting for perfect quality. 05 has confirmed V1.63 as the R2 candidate and is sealing its handoff separately. This slice deliberately uses existing R1 schemas and synthetic result fixtures to test the outer protocol; that is not a claim that R2 has already been received or integrated. Algorithm version replacement must retain source/profile/schema compatibility records and leave old attempts/results bound to their original version.

## Request and identity rules

`JobServiceClient` requires an explicit authorization and injected transport; there is no default live endpoint or transport. An unauthorized HTTPS origin causes no request. A same-origin no-media preflight validates principal, service scope, contract, source and accepted profile before a multipart permit exists. Multipart starts with `request_context`, binds the actual manifest/frame bytes and sorted path/hash/size list, rejects reserved/unsafe frame names, and applies one shared byte budget. No automatic retry, new attempt ID, identity migration or model execution follows an error.

The wire layer validates mandatory keys, duplicate/escaped-duplicate JSON keys, integer revisions, states, cancellation meaning, original result byte count/hash and schema identity. Both query and business-cancel requests retain the expected principal/scope and original attempt. The existing response type does not expose response headers: sending `no-store` and using the existing no-cache transport does not prove the server emits correct cache headers. That remains a backend HTTP gate.

## Before-send durability and reopen

The coordinator first wins the existing manifest-keyed exclusive dispatch guard, shared with the older research client. Only its winner creates a complete `CloudJobAttemptsV1` record with the new UUID. This order prevents an old-client race from producing a false mapping to an unsent UUID. If journal persistence then fails, the older guard remains, zero job POSTs occur, and the package stays blocked for reconciliation rather than silently creating another attempt.

The additive schema-1 journal holds identities, fingerprints, revisions and result references, **not tokens, raw media, original filenames or user prose**. A cross-instance file lock serializes mutations. Atomic protected writes flush the file, journal directory and its parent. Missing alone means absent; corrupt, unknown-version, oversized, symbolic-link or inaccessible records fail closed. File/protection and actual power-loss behavior still require device fault testing; simulator reopen is not proof of hardware durability.

`recover` needs the caller's original validated package/request and bound authorization. It queries only the original Attempt and Job, including when the result is isolated; it never calls POST jobs. UI discovery, persisted-package reopening and presenting recovery actions remain the next composition step. A 404, 410, authentication error or lost response does not clear the guard or delete old Diary/Your Story data.

## Independent revisions, cancellation and result admission

Attempt and Job revisions are independent; stale snapshots do not regress state. Identity conflicts, contradictory equal revisions and impossible transitions isolate the record without replacing the original result reference. `PREVENTED_START` is sticky proof, whereas `NOT_CONFIRMED` and local cancellation intent do not claim the work stopped or costs disappeared. Legitimate later completion may still be received. Local semantic isolation is distinct from a server Job `RECONCILIATION_REQUIRED` state and is not automatically cleared.

The R1 coordinator rejects an incompatible result schema or missing provider/model configuration before preflight/claim. State queries and cancellation remain available without algorithm result decoding. Schema equality is only a structural prerequisite, not authorization to switch arbitrary source/profile semantics.

Result bytes must pass transport fingerprint, pinned adapter and exact expected provider/model checks. The append-only research archive is **staging**, not a published Diary or availability pointer. After staging, `finalizeResult` compares the complete expected journal record under its lock and requires result eligibility. A concurrent cancellation/conflict rejects pointer publication; harmless unlinked staged bytes may remain. Repeating a local save or GET does not resubmit to the model. A future UI must consume only eligible journal references and must not enumerate staged records as approved memories.

## Verification and rollback

Reproduce with `bash scripts/test_job_recovery_simulator.sh <already-booted-simulator-UUID>`: exact simulator validation, all internal unit tests, Consumer Release compile, result summary and unchanged project-file guard. All new transport replies and images are local synthetic fixtures; no real dataset is loaded. Initial build attempts exposed nested Swift Testing macros and an actor read inside a synchronous comparison autoclosure; both were split into explicit intermediate values, with failed logs retained separately.

Independent review led to the old/new claim ordering repair, directory flushes, conditional result pointer and isolated-but-queryable recovery. Project APP099 records final measured checks rather than treating review as execution. Full BE001 HTTP cases, backend/client joint fixtures, real iPhone restart/disk-full/power-loss, cloud deployment, R2 adaptation, UI wiring, real-date placement, model quality and full internal Beta remain separate gates.

All changes are additive new files; Xcode project structure, existing Diary/import/Your Story/profile schemas and old rollback tags remain unchanged. Returning to APP096 code without uninstalling ignores the new job journal; the shared dispatch guard stays to prevent silent old-client retransmission. Code rollback does not erase remote jobs, unspend fees, recover user data or permit a fresh request. Preserve journals and original package identities; do not delete guards to make a test pass.
