# APP-ENG-113 — V0.2 injected response state-machine acceptance

Recorded 2026-09-05. Status: `APP_INJECTED_RESPONSE_STATE_MACHINE_PASS / BACKEND_202_NOT_PROVEN`.

This checkpoint accepts one narrow App-side result: the V0.2 client now rejects any fabricated new-admission `202` unless the fully bound Job is exactly revision 1, `QUEUED`, `NOT_STARTED`, has no result, cancellation, or error, and carries `replayed=false`. A `200` still requires `replayed=true` and may describe a valid later state of the same bound attempt. The existing durable coordinator continues to save the evidence receipt, dispatch guard, and schema-2 journal before POST and to recover the original Attempt/Job with GET only.

Every response used by the new tests was constructed inside the App test process. `response_origin=APP_TEST_INJECTED`, `backend_response_used=false`, `backend_202_proven=false`, and `post_response_fabricated=true`. This is not Backend admission evidence.

## Frozen implementation

- Input checkpoint commit `19f74f50ded9ff7fcc85a854dd8784a0da533406`, tree `463360c68f76643b0608114f55ce3e874ec70960`; input document SHA256 `f07b5e8812cbd119070633fec897637adf55e9793657f900970003c93711dbc4`.
- Implementation commit `de912a0dadcd9173b9bea383f25cdcc22b2c72f8`, parent `19f74f50ded9ff7fcc85a854dd8784a0da533406`, tree `442de4be8a5c1b2d986b8012110472680f235b7b`.
- Production change: only `DiaryOneProductIntegration/JobServiceClient.swift`, SHA256 `522c6cfea356c199f8f8d5c4a63e2081ac0a2095c234c1e7e77749694858c996`.
- Permanent test: `DiaryOneTests/APP113V02AdmissionStateMachineTests.swift`, SHA256 `442d513175b07be8300e4a47dd566d86397b084cc97af65ef2cefb0f5d530f4e`.
- The Xcode project file was not edited; its protected SHA256 remains `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`.
- The guard is V0.2-specific. V0.1 was not silently tightened. Coordinator, journal/store formats, UI, composition, Figma, R1/R2 algorithm sources, Backend, SDK, Firmware, Diary, and Your Story were not changed.

## Isolated proof

The test-only identity is intentionally unrelated to BE005 and the future BE007 profile:

- origin `https://app113-injected.invalid`
- profile `app113_v02_r2_injected_state_fixture_v1`
- principal `app113-injected-principal-001`
- scope `app113-injected-scope-001`
- deployment `app113-injected-deployment-001`

Each fixture creates only two solid-color 20×20 JPEGs in its own unique temporary library; the complete suite creates six fixtures, 12 JPEGs, and six independent temporary libraries. It does not read the phone, Photos, App container, desktop media, existing Diary, Your Story, credentials, or Bundle fixtures. Its transport is an injected actor; it creates no URLSession, listener, worker, algorithm, provider, model, network call, or cost.

Five permanent test methods cover the six frozen cases:

1. Exact V0.2/R2 initial `202` creates one schema-2 journal and binds every Job/context identity field; reopening reads the same Attempt/Job using GET only.
2. A lost 202 response preserves the original receipt, claim, attempt UUID, and guard; reopening finds the same Job without a second POST.
3. `422 EVIDENCE_INVALID` preserves all guards and converges through the original Attempt GET to durable `REJECTED / job_id=null`, with no Job GET or retry.
4. Foreign-binding and malformed 202 responses accept no Job into the journal, retain all guards, and cannot cause another POST.
5. The status/replay matrix accepts a valid identity-bound later `200 + replayed=true` and rejects `202 + non-QUEUED`, `202 + revision>1`, `202 + cancellation`, `202 + error_code`, `202 + replayed=true`, and `200 + replayed=false`.

## Validation evidence

The final selected suite passed 5/5 on iPhone 16 Pro iOS 18.3.1 Simulator. The full gate then ran from the clean committed implementation `de912a0dadcd9173b9bea383f25cdcc22b2c72f8`: **822 expanded cases / 355 test methods, zero failures, skips, or expected failures**. Consumer `DiaryOne` Release compiled; BE004 38-resource and BE005 126-resource provenance gates passed; the Xcode project guard passed.

The exact durable XCTest summary is `APP-ENG-113_unit_summary.json`, SHA256 `21719b888294977428f7e1e1edf9b24070ab179d4f367977b52ee030a43ba1b4`. The machine-readable acceptance record is `APP-ENG-113_validation.json`. Transient full-gate logs remain under `/private/tmp/DiaryOneJobRecovery-Gate.YVmIW8`; their hashes are recorded, but the temporary directory is not long-term authority.

Failure history is retained rather than hidden. The first selected build stopped before any test executed because a test-only actor property was awaited inside a Swift Testing assertion autoclosure. Values were captured before assertions. A subsequent 5/5 run exposed one harmless unnecessary-`await` warning; that warning was removed before the final selected and full clean-commit runs.

Two independent read-only reviews found zero remaining P0, P1, or P2 issues after the V0.2 scope guard and explicit identity/persistence assertions were corrected.

## Publication, rollback, and next gate

This file is deliberately non-recursive: its own final commit and annotated tag are bound after commit by the Project APP113 publication checkpoint. The planned immutable tag is `app-v02-injected-state-machine-20260905`. The prior accepted rollback authority remains `app-v02-multipart-parser-gate-20260905`; `app-v02-admission-state-input-20260905` is an additive input/provenance checkpoint, not a replacement rollback authority. Existing tags must never be moved. Rollback uses a separate checkout of the prior accepted tag or a later scoped revert, never a reset of the shared worktree, deletion of journals/evidence/Diary/Your Story, App uninstall, or an assumption that source rollback cancels a remote effect.

Explicitly excluded: a real Backend `202`, Backend parser/profile/policy acceptance, a persisted Backend Job, worker/R2 execution, result retrieval, Diary publication, formal App composition/UI activation, live HTTP/TLS/auth/cloud deployment, real media or phone testing, UI/Figma changes, SDK/Firmware, prompt/language/model-quality/cost evaluation, power-loss testing, complete Beta acceptance, and Production readiness.

The next joint gate remains separate: BE007 must first freeze and prove a new isolated offline admission profile with one Attempt and one `QUEUED` Job, zero worker/model/network execution, and exact replay. APP114 may then consume the Backend's original response bytes. The APP112 body remains bound to BE005 and cannot be relabelled.
