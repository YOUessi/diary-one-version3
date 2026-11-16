# APP-CLOUD-005B — Formal App / Cloud 005 offline alignment acceptance

Date: 2026-09-10. Status: **OFFLINE CONTRACT ALIGNMENT ACCEPTED**.
Not live deployment, paid-model acceptance, real-media acceptance, device/UI
acceptance, whole-day capacity, or production readiness.

## Inputs, change, and compatibility

Input checkpoint: `APP-CLOUD-005A_alignment_input.md`, committed at
`e151c3f674a12ff4b0aa5da5844e0ebdd28b202c`.
Implementation and full-gate input: `9ba1657a889879a45567ed51287c7af46cb94b5d`.
Cloud executable source remains `56d941fdc9fe58bf9973ff811c87fa6743e27ef7`;
Cloud checkout `257205a6aec42f7560a75fc5fc5e8714b6f78eaa` was not modified.

The ONLY runtime behavior change is the new-job default profile:
`r2_v163_qwen3_vl_flash_20260122_v1` ->
`r2_v163_qwen3_vl_flash_20260122_prompt_json_v2`.
R2/V1.63 algorithm, provider/model, result schema, origin and certificate checks,
consent, persistence, Figma English UI and Xcode project membership are unchanged.

Stored authorizations and claims are NOT migrated. A saved old-profile claim
fails closed under the new default, unchanged and without a network request.
This is safety behavior, not completed legacy-profile recovery support. Do not
delete claims, switch their profile strings, or create replacement attempts.
Review old outstanding attempts separately before a real-device upgrade gate.

## Independent producer-consumer evidence

`scripts/check_cloud005_contract.py` reconstructs the exact accepted Cloud archive
using its committed source and checks the release archive digest before import.
It invokes the actual authenticated `JobService.handle` and `RuntimeConfig` in
an isolated temporary directory. A process-local synthetic POST creates the
occupied state; no listener, execution coordinator, worker, provider request or
real credential is involved. Socket construction is explicitly forbidden.

Four frozen resources under `DiaryOneTests/ResearchFixtures/Cloud005_*` contain
original fresh/occupied service-info bytes, non-secret execution constants, and
their provenance inventory. App code is not an input to their producer.
Manifest SHA256: `05f2b8188fe599c53a04a1dc54478ca9b3bd59a188c7c8c6866466817bfa5d01`.
Git treats these resources as exact bytes; Swift and the standard offline gate
check the pinned inventory. Normal App tests do not require a Cloud checkout.

Producer reconstruction command (Python 3.12+ with Cloud's cryptography dependency):

```
python3 -B scripts/check_cloud005_contract.py --cloud-repo /Users/gordonhsing/Projects/Nexleap/Diary-One-Cloud
```

Default `python3 scripts/check_cloud005_contract.py` performs only bundled
provenance checks and is included in `test_job_recovery_simulator.sh`.
Future profile/source changes need a superseding checkpoint and newly reviewed
producer artifact, not an edit to expected App values until a test passes.

## Tests and retained evidence

All evidence below is archived under `docs/checkpoints/evidence/APP-CLOUD-005/`.

- Red proof: before the profile change, four of five selected test methods
  failed, including exact profile mismatch and preflight identity rejection.
  This was an intentional isolated candidate run, not an accepted App build.
- Green focused run: **10 expanded cases / 8 methods, zero failures or skips**.
- Committed full App gate: **855 expanded cases / 379 methods, zero failures,
  skips, or expected failures**, iPhone 16 Pro iOS 18.3.1 Simulator.
- Consumer `DiaryOne` Release compiled; the full gate exited zero.
- Cloud 005 isolated archive: **46 tests passed**, including its sealed provider
  serialization boundary and loopback-only TLS tests. Provider HTTP is fake;
  this is not model quality evidence.
- Cloud fixture reproduction matched byte-for-byte. BE004 (38) and BE005 (126)
  original-resource provenance gates passed.
- Xcode guard passed before/after. Project SHA256 remains
  `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`.

New/existing composition coverage includes shipping identity vs independent
Cloud constants, original preflight response, old/future profile rejection,
occupied runtime refusal, zero-network preparation/cancellation, single confirmed
POST, duplicate-submit refusal, GET-only recovery, and the actual three-asset
boundary: three synthetic photos admitted, four produce zero POSTs.

Known unchanged limitation: after a local size/count rejection inside the current
coordinator's durable-claim fence, the claim is retained and the UI uses the
conservative `outcomeUnconfirmed` path. The test proves zero upload, but does not
claim ideal over-limit UX or safe automatic retry. Improve the pre-claim local
validation boundary in a separate scoped stage; never fix it by clearing claims.

This batch tests exact Cloud service-info plus App composition. Its queued Job
response in the composition test remains a process-local test double, explicitly
not a new claim of exact Cloud-completed-result-to-Diary or live HTTP acceptance.
Prior result admission/publication regression tests passed in the full suite.

## Rollback and next gate

For a code rollback, use a reviewed revert of implementation commit `9ba1657`;
retain this evidence and input checkpoint. Do not hard-reset the shared checkout,
revert an entire App container, uninstall the iPhone App, or remove saved media,
claims or cloud snapshots. Pre-change App code deliberately cannot submit new
jobs to Cloud 005; a code rollback is not a service-state rollback.

Next: resume the separately authorized Cloud 005 deployment / single synthetic
paid test only after its deployment-tool access blocker is resolved through an
allowed path. Then pair/install the verified App for a small, explicitly selected
and confirmed iPhone-media test. No such deployment, phone install, pairing,
real-media upload or paid call happened here. No infrastructure credentials were
read or changed. Cloud 005 remains a single-attempt, three-asset staging gate;
repeatable daily and whole-day operation still needs a separate capacity and
persistence stage. Do not substitute the separate demo project for this path.
