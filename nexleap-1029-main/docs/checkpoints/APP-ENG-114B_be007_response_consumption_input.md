# APP-ENG-114B — BE007 raw response consumption input

Recorded 2026-09-05 10:56 CST. Status: `INPUT FROZEN / IMPLEMENTATION NOT STARTED / OFFLINE ONLY`.

## Position and authority

This App-owned input follows APP114-A capture acceptance `d88519564e210ad3f0925b4cdc7135d361f441e3` and the Project selection commit `db455796725d1d8a33d723c5e792f9079b4dba43`, annotated tag `app-eng-114b-be007-response-input`, tag object `8917fe9eb1f63e1f453ff8f8507d7af70620f3b5`. APP114-B may now prove that the production App client consumes the Backend's original admission and recovery body bytes. This file is an input checkpoint only; it does not claim the App implementation, HTTP, cloud, worker, algorithm, result, Diary, or iPhone path has passed.

The Backend acceptance authority is local commit `e23d0eb3f809aab6c868049c41e66ea5cbfa59d6`, tree `c3605b7f5b8206c61fc8118b888536ebb810138f`, annotated tag `be007-app112-synthetic-admission-r1`, tag object `e38d710cc88b38381eca763f94bdd38a08cf55f9`. Its hardened implementation is `6f6f467e9ec02b88952097aadee7de07a388ac41`, tag `be007-app114a-admission-impl-r2`. The Backend repository has no remote, so no GitHub publication is claimed here.

## Selected original bytes

Only `/Users/gordonhsing/Projects/Nexleap/Diary-One-Backend/artifacts/BE007-20260905-r2/exchange/responses/` may be copied. The `r1` directory remains rejected pre-acceptance history.

| Resource name in App | Status | Bytes | SHA256 |
| --- | ---: | ---: | --- |
| `BE007R2_post_202.json` | 202 | 669 | `bd5a178edf30a555f4598407172e9433f9f7bf98c9e842740390fde57dd6b613` |
| `BE007R2_recovery_attempt_200.json` | 200 | 366 | `89b71cadc1eff258d3e5bb37c05f990119f40135ae8965101abffa5896cb0e4c` |
| `BE007R2_recovery_job_200.json` | 200 | 652 | `74a347ce2dd677ca0baf1c011715099b646c76babf06f8934b78163bc68eaa32` |
| `BE007R2_result_not_ready_409.json` | 409 | 136 | `6fc8e612509a952b183a08795c7179c35e29464de330b00826f1c4cebce151d9` |
| `BE007R2_replay_200.json` | 200 | 668 | `3e3fd4e5d3da0494ac32d57a773bf7b872afc5fb6703f11b6d1224376540422a` |

The exact attempt is `427f134d-d535-46ca-8ab8-904d14712ad5`; the exact Job is `43b2c387-537e-46f6-85e3-1db2ff2c3ccf`. Identity remains V0.2 / `be007_app112_synthetic_admission_v1` / R2 source `f27855e67c4aca3b010c012a66ea0bf1ec2b4c6018d1b8800c6d26245b9bc138`.

The App fixture files must equal these bytes before decoding. They are not recreated by encoding the receipt's parsed JSON. The Backend replay body is negative/diagnostic evidence only and may not be used as a second App POST response.

## Narrow implementation contract

1. Keep `JobRecoveryCoordinator.submitOnce` as the production path. Add only a default-random, injectable attempt-ID factory so this offline test can bind the already sealed Backend response; the production default remains a fresh `UUID()`.
2. Reconstruct the already accepted synthetic R2 package and source ledger without user media. Use the existing exact APP112 manifest/frame payload and verify all byte/hash bindings.
3. Inject a closed transport that accepts exactly `GET service-info`, one `POST jobs`, then after a new coordinator instance exactly `GET attempt` and `GET same job`. It returns the selected original Backend bodies without reserialization and never creates URLSession or a listener.
4. Assert the first coordinator persists the exact schema-2 journal, dispatch claim and evidence receipt before accepting the Job. Assert the reopened coordinator uses the same context/attempt/job and leaves total POST count at one.
5. Fail closed on a changed response byte, foreign Job/Attempt, wrong order, body-bearing GET, extra request or response limit drift. Existing APP113 injected behavior, BE004, BE005 and historical archive compatibility must remain unchanged.

This slice does not request a result, run BE008, publish a `DiaryDayResult`, add App configuration or UI, read Photos, access credentials, or perform network/model/cloud work. No Figma action is required because no visible state changes.

## Verification and rollback

Before acceptance, run the selected APP114-B test, the complete App test plan, Consumer Release, BE004/BE005 provenance checks, and the Xcode project guard. Record failures rather than weakening fixtures or checks. Save implementation and acceptance as separate commits/tags and publish the accepted App branch/tag to the existing private remote with exact readback.

Rollback never deletes journals, receipts, fixtures, imported originals or remote jobs and never converts a reopen into a fresh POST. A contract mismatch requires a superseding input checkpoint. APP114-B acceptance only unlocks the separate BE008/APP115 worker-result-Diary stage.
