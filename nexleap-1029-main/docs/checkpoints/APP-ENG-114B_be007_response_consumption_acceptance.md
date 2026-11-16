# APP-ENG-114B — BE007 exact response consumption acceptance

Recorded 2026-09-05 11:12 CST. Status: `APP114 OFFLINE ADMISSION/RECOVERY PASS / APP115 WORKER-RESULT-DIARY NOT PROVEN`.

This checkpoint accepts the App half of the BE007 admission exchange. The production `JobRecoveryCoordinator` consumed the Backend's five original response bodies through an in-process, body-exact transport: service discovery, one jobs POST, accepted Attempt recovery, queued Job recovery, result-not-ready, and replay. Reopening used only GET and never issued a second POST. A changed `202` body failed closed and retained the durable one-submit guard.

This is an offline contract and persistence acceptance, not the requested phone-to-cloud full chain. No URLSession, listener, worker, algorithm, model API, Diary publication, phone installation, real media, or user credential was used.

## Rollback chain and exact scope

- APP114-B input: commit `dbbb34f6aed1b22f1e47f3ad8acdebc1f0b16340`, tree `f58070243b3e1c9661a2df3dd6b7695f656d9ae5`, annotated tag `app114-b-be007-response-input-20260905`, tag object `d23c722609db91f30d8cbb8c632e4f3d95150d54`.
- Implementation: commit `39e65138ee18fea49622dd638ddeeb1549290aad`, tree `ec9fbbc02d264ab5124b041396e7a391b3c1531d`, annotated tag `app114-b-be007-response-impl-20260905`, tag object `5151bc06208508b6a673ec1e33656a0282af5575`.
- The implementation changes exactly one production file, one test file, and five byte-exact Backend response fixtures. It does not change `DiaryOne.xcodeproj/project.pbxproj` or any consumer UI.
- The sole production change injects attempt-ID creation for deterministic verification. The default remains a newly generated UUID, so normal App behavior is unchanged.
- This acceptance record is non-recursive. Its own final commit, tree, acceptance tag object, and private-remote readback are recorded by the outer Project publication checkpoint.

Rollback means checking out a recorded tag in a separate worktree or making a scoped revert. Never reset a shared worktree or delete an App container, imported assets, receipts, journals, Diary entries, or Your Story data.

## What is now proven

The accepted flow is:

`exact APP112 synthetic package -> service-info GET -> one jobs POST -> exact Backend 202 -> durable Attempt/Job journal -> App restart simulation -> Attempt GET -> Job GET -> no second POST`

The App verifies the same manifest, identity, service scope, attempt ID, Job ID, admission state, Job revision, and `NOT_STARTED` external-effect state. It writes both the current recovery journal and the legacy one-submit guard. If the response changes from `"replayed":false` to `"replayed":true`, the App reports an unconfirmed outcome and still refuses a second POST.

The five copied response files retain the Backend byte counts and SHA256 values:

| Response | Bytes | SHA256 |
| --- | ---: | --- |
| `BE007R2_post_202.json` | 669 | `bd5a178edf30a555f4598407172e9433f9f7bf98c9e842740390fde57dd6b613` |
| `BE007R2_recovery_attempt_200.json` | 366 | `89b71cadc1eff258d3e5bb37c05f990119f40135ae8965101abffa5896cb0e4c` |
| `BE007R2_recovery_job_200.json` | 652 | `74a347ce2dd677ca0baf1c011715099b646c76babf06f8934b78163bc68eaa32` |
| `BE007R2_result_not_ready_409.json` | 136 | `6fc8e612509a952b183a08795c7179c35e29464de330b00826f1c4cebce151d9` |
| `BE007R2_replay_200.json` | 668 | `3e3fd4e5d3da0494ac32d57a773bf7b872afc5fb6703f11b6d1224376540422a` |

## Test evidence and failure history

The final selected run passed all three APP114-B methods. The first run exposed a test-only Swift concurrency error because asynchronous reads were placed inside XCTest autoclosures; values are now awaited before assertion. The next run exposed a test-only fixture layout mismatch with the production receipt store; the fixture now uses the pinned R2 evidence directory. Neither failure changed production semantics, contacted a network, or touched user data.

The complete gate then ran from the clean committed implementation on iPhone 16 Pro iOS 18.3.1 Simulator and passed: **826 expanded cases / 359 test methods; zero failures, skips, or expected failures**. Consumer `DiaryOne` Release compiled. The Xcode project guard passed with protected SHA256 `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`. BE004 38-resource and BE005 126-resource original-byte provenance checks also passed.

The exact saved unit summary is `APP-ENG-114B_unit_summary.json`: 1,149 bytes, SHA256 `7936b817c7331db59c82d7ba2a6d50467ccf0ec25a19663551f8320d7c4a8a70`. The structured acceptance record is `APP-ENG-114B_validation.json`: 4,792 bytes, SHA256 `d625a46faee98655fd10831cd47c19e758defd88ad409560df51585fd0af36a4`.

## Next gate

APP114 is complete only for offline admission and restart-safe recovery. The next bounded step is BE008/APP115: an offline worker must claim this queued synthetic Job, run the pinned recent R2 algorithm version, save an exact result, and hand those original result bytes to the App. The App must then validate and publish the result into Diary, survive restart, and continue to avoid automatic retry.

Only after that offline worker-to-Diary path is accepted may a separate online deployment slice add TLS, authentication, secrets, cloud storage policy, and one synthetic network test. A phone media run remains owner-triggered: the App may access only items explicitly selected in the system photo picker, and one small approved selection may be sent only after the live destination and privacy gate are visibly confirmed.
