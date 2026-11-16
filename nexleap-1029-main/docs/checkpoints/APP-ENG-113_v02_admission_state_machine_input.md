# APP-ENG-113 — V0.2 admission response and durable state input

Recorded 2026-09-05 before implementation. Status: `APP INJECTED-RESPONSE INPUT FROZEN / BACKEND 202 NOT YET PROVEN / NO LIVE ACTIVATION`.

## Why this is a separate rollback unit

APP112 proved that the committed App serializer produces a multipart body that the Backend production parser consumes unchanged. The existing BE005 exact-nine-input profile then correctly returned `422 EVIDENCE_INVALID`, one `REJECTED` Attempt, and zero Jobs. It did not prove admission.

The next safe unit closes only the client-side meaning of a new admission response and its durable recovery behavior. A real Backend admission remains a later joint `BE007 -> APP114` gate. Worker execution, R2 output, result publication, UI wiring, and live networking must not be combined with this unit.

## Frozen baseline

- App commit `292804ae5142aed69001036168790c16dc24bba9`, tree `13e91c61b066c887ac54feb08c31123abbcf229a`, annotated rollback tag `app-v02-multipart-parser-gate-20260905`.
- Project APP112 commit `d2877976cd65379d30c77316fa629b124baedaff`; Backend BE006 commit `3c8d2df69d82e4e0b0ee3d276053bed547d57cc3` and tag `be006-app-v02-handoff-verifier-r1`.
- Contract `diary_one_jobs_draft_v0.2`; fixed R2/V1.63 source SHA256 `f27855e67c4aca3b010c012a66ea0bf1ec2b4c6018d1b8800c6d26245b9bc138`; result schema SHA256 `10f8c36cc0548873cc7a1c88cd8216da167fbb6f05ac9bd83768f61729679b13`.
- The existing APP112 request remains bound to `be005_r2_v163_fixture_v1`. It cannot be relabelled or edited into a new admitting profile. A later Backend profile must have a new identity, scope/store, immutable input binding, and evidence.

Current protected source fingerprints:

- `JobServiceClient.swift`: `e77ce156653526d48d8c52f3cd331df94edb75b019aa7dfe1546788dca0dfd51`.
- `JobServiceWire.swift`: `f6bc3d524be2973cc40455c6e8c2942c40c9bedf475cea6cb57fc182e8eaa089`.
- `JobRecoveryCoordinator.swift`: `eb2f70888e848a62f2e3888b888f8d8eecc46a80be4f7e818a66dd59c9a2e2f8`.
- `JobRecoveryState.swift`: `f4835e9e716b3c38621f77076d1b305c606a5cef42906f8dc91a8b2004316d77`.
- `FileJobRecoveryStore.swift`: `f76c4cd27dcffe3dc5b1ac4e56d1e64cc26a8e37306a3f11a7823f8b084ce000`.
- `FileResearchDispatchStore.swift`: `a91e6d623345dc90f6df3d2ee3b0ae214be9515e484a10b3cd478378e462a958`.
- `FileResearchEvidenceReceiptStore.swift`: `44645925cadeda960918ed0a765890066d16d1a778905189ebbd60e2154716fb`.
- `ResearchHTTPTransport.swift`: `cd1d85efed58b3c4f62e7318d4df25df6f92b43b9e84ddddc3a4a9d2468df949`.
- `DiaryOne.xcodeproj/project.pbxproj`: `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`.
- `scripts/test_job_recovery_simulator.sh`: `bcdc597f66c9b76471557305fca443d5eac26c80fb36eda30bcf7997ddf77a46`.

Any drift before implementation requires a superseding input checkpoint; do not silently update these values.

## App-side invariants

1. A new POST may accept HTTP `202` only when `replayed=false` and the returned, fully identity-bound initial Job is exactly `revision=1`, `state=QUEUED`, `external_effect_state=NOT_STARTED`, `result=null`, `cancel_requested=false`, `cancel_effect=NONE`, and `error_code=null`. Any other valid general Job state or later revision is still invalid as a *new-admission 202*; it is not proof that admission succeeded.
2. HTTP `200` from POST is accepted only with `replayed=true`; it may describe a valid later state of the already-bound original Job. `202 + replayed=true` and `200 + replayed=false` remain invalid.
3. The local evidence receipt, legacy dispatch guard, and schema-2 Job journal are saved before POST. A malformed response, explicit refusal, cancellation, connection loss, or local parsing error never deletes these records, changes the attempt UUID, rebuilds evidence, or permits an automatic second POST.
4. After an uncertain submission, reopening uses the exact saved authorization/context and performs only GET of the original Attempt/Job. Identity-decode failures leave the journal unchanged; strictly older revisions are ignored; same-revision conflicts, foreign Job IDs, or illegal forward transitions enter reconciliation quarantine instead of overwriting trusted facts.
5. A known `422 EVIDENCE_INVALID` does not mean the payload definitely stayed on the phone. The App retains the claim, reports submission outcome as unconfirmed at this layer, then may use the original Attempt GET to converge to the Backend's durable `REJECTED / job_id=null` fact. It never converts rejection into an empty diary or a retry permission.
6. This slice uses only generated 20x20 JPEGs, an isolated temporary library, and an injected in-process transport. It must use the separate test-only origin `https://app113-injected.invalid`, profile `app113_v02_r2_injected_state_fixture_v1`, principal `app113-injected-principal-001`, scope `app113-injected-scope-001`, and service-info deployment `app113-injected-deployment-001`. Those identities are XCTest-only, may not equal BE005 or future BE007 identities, and grant no Backend meaning or authority. Existing BE005 helpers/default identities must not be reused to fabricate a 202. It must prove zero URLSession/network, zero phone/Photos/App-container/desktop-media reads, zero worker/algorithm/model calls, zero credentials, and zero cost.
7. Machine-readable acceptance evidence must state `response_origin=APP_TEST_INJECTED`, `backend_response_used=false`, `backend_202_proven=false`, and `post_response_fabricated=true`. The only permitted success label is `APP_INJECTED_RESPONSE_STATE_MACHINE_PASS / BACKEND_202_NOT_PROVEN`; an unqualified `admission passed` claim is forbidden.

## Minimal implementation and tests

Expected production change is limited to strict POST response validation in `JobServiceClient.submit`. Expected test addition is one filesystem-synchronized file, `DiaryOneTests/APP113V02AdmissionStateMachineTests.swift`; no Xcode project edit is expected.

The permanent tests must cover at least:

1. V0.2 + R2 synthetic package + exact initial `202/replayed=false/QUEUED/revision=1`: one POST, one schema-2 journal, exact attempt/Job/context binding.
2. Reopen after admission: GET-only recovery of the same Attempt/Job and no second POST.
3. Lost 202 response: original receipt/claim/attempt identity survives; GET-only recovery finds the same Job.
4. `422 EVIDENCE_INVALID`: the claim survives; an original Attempt GET can converge to `REJECTED` with zero Job; no second POST.
5. Foreign or malformed 202: no Job is accepted into the journal, durable guards remain, and no retry occurs.
6. Status/replay matrix, including acceptance of identity-bound `200 + replayed=true` for a valid later state of the same original Job without another POST, plus rejection of `202 + non-QUEUED`, `202 + revision>1`, `202 + cancellation`, `202 + error_code`, `202 + replayed=true`, and `200 + replayed=false`.

Run the smallest selected tests first. If they pass, run the full `DiaryOneTests` gate, Consumer Release build, BE004/BE005 provenance checks, and Xcode project guard on the already-selected iPhone 16 Pro iOS 18.3.1 simulator. Record initial failures separately from the accepted run. Implementation completion and test evidence remain separate claims.

## Joint handoff after APP113

07 owns the new Backend admission profile and must first freeze its profile ID, principal, service scope, deployment/store identity, limits, exact synthetic input policy, and `202 -> QUEUED` response invariant. It must not loosen or rename BE005. Once that input is committed, the App must generate a new raw multipart body using the new profile identity; APP112 bytes cannot be reused under another label.

BE007 may then prove parser pass, exact fixture-only admission, one Attempt, one QUEUED Job, and exact replay without invoking worker code. APP114 may consume the Backend's original response bytes and bind both repositories. Only that later joint evidence may say Backend 202 admission passed.

## Explicit exclusions and rollback

This input does not authorize or prove Backend admission, worker/R2 execution, result retrieval, Diary or Your Story publication, App composition/UI/Figma changes, live HTTP/TLS/auth/cloud deployment, real media/phone/Photos access, provider API/model calls, fees, date/location interpretation, SDK/Firmware, performance/power-loss testing, complete Beta acceptance, or Production readiness.

Before APP113 acceptance, rollback authority remains `app-v02-multipart-parser-gate-20260905`. After acceptance create a new annotated tag without moving any existing tag, publish the exact App branch/tag to the authorized private remote, and independently read both back. Rollback uses a separate checkout or later scoped revert; never reset the shared worktree, delete journals/evidence/Diary/Your Story, uninstall the phone App, or assume code rollback cancels a remote effect.
