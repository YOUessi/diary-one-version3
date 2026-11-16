# APP108 — Original evidence receipt and persisted recovery acceptance

2026-09-05. `OFFLINE ORIGINAL PACKAGE / JOURNAL RECOVERY PASS; NO UI OR LIVE ACTIVATION`.

## Accepted result

The original R1/R2 evidence package can be reopened from its manifest hash, preserving original bytes, source order/metadata, budget, session and task identity. Missing or corrupt packages do not prevent querying/cancelling the original journal-bound task, but cannot receive a result through the new persisted entry. No rebuild, fresh attempt ID, automatic POST or Diary publication occurs during recovery.

Input App `2225032bb343de519030cbbcd2a8234f1e78e9de`; implementation decisions were saved first in Project `4dc00283f4e709a0d013dc147a08e68208d27e06` and review clarification `bf10ec8b827acaf10600cb6f45db31fc588817d0`. Full implementation input is APP107 beside this file. Output commit and exact private-remote ref readback are recorded separately in Project APP108 after commit.

## Implementation and review

- Append-only `ResearchEvidenceReceiptsV1`, schema1, 2MiB receipt cap, original full local source snapshots and original budget. Receipt is outside multipart inventory: no media, absolute file paths, credentials or cloud authority. Source time/location remains local and is not upgraded from fallback to verified capture metadata.
- Exact base/revision/UUID package location; original manifest hash/bytes, ordered asset IDs, source hash/size/type/extension, every frame and exact directory inventory are checked. Receipt/package reads reject linked ancestors and hard-linked files. Original imported-file staging alone retains its existing platform-root alias compatibility. Protected payload constructors remain private.
- Receipt save precedes both dispatch claims and POST, with a process lock, same-content idempotence, conflict refusal, atomic protected writer, readback and file/directory/base synchronization. Failure never deletes receipts/packages/claims. An orphan receipt is not permission to create a replacement journal.
- Single-level interruptible discovery accepts at most 4096 original journal keys. Unexpected names, links, directories and overflow fail explicitly; corrupt contents remain discoverable for later diagnostic load, never become an empty/retryable task list. Direct journal reads also reject hard links.
- Manifest-only status and explicit cancellation use original journal authorization/context even without a valid package. Result receiving compares every reconstructed payload part with the original journal context and rechecks current ledger before/after GET and after staging append. Journal finalization still uses its existing locked expected-record comparison.

Independent static review identified and closed two small gaps before compilation: direct journal reads now match discovery's hard-link rejection, and receipt-based result receiving verifies all original context parts rather than only bundle.json. Tests were added for both. The test agent's connection failed during its last supplement; root completed only that remaining test work, and the independent reviewer rechecked the final file before the gate. No overlapping source edits or partial unreviewed commit were made.

## Actual validation

**816 expanded cases / 349 methods; zero failures, skipped or expected failures. Consumer Release and Xcode project guard passed.** Added 65 cases / 17 methods: receipt 30, persisted coordinator/discovery 35. The first full build/test run passed. Existing R1/R2, BE004/BE005, UI-support/domain and limit/version tests remain in the full internal unit suite; this run did not execute UI interaction tests.

Gate: `/private/tmp/DiaryOneJobRecovery-Gate.0o2V68`; command `bash scripts/test_job_recovery_simulator.sh 5533BC47-F129-4D4B-9187-8301DF2AEC4D`. Previously selected iPhone 16 Pro simulator, iOS18.3.1. Original BE004/BE005 provenance gates passed before compilation. Xcode project SHA is unchanged: `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`.

`APP-ENG-108_unit_summary.json` retains the original summary (SHA256 `9aa0595ec8a7bc9301407e2f11b792dea86d1433f448e6237668b4eee39099c3`). `APP-ENG-108_validation.json` retains source/test hashes, review disposition, raw unit/Release/guard logs, limits and explicit exclusions. These durable files do not depend on the temporary DerivedData/xcresult directory surviving.

The new synthetic scenarios verify original-hash reopening, R1/R2 isolation, no duplicate POST, damaged/missing receipt/package behavior, ledger changes, write failures, all-part tampering, corrupt/hard-linked journals and the exact 4096/4097 boundary. Two deliberate deletion windows—while result GET returns and after result staging writes—leave no savedResultID. The latter may retain unlinked append-only staged bytes, not an available Diary item.

## Limits, rollback and next gate

Recreated local stores are not a true phone process kill or power-loss test. Cross-actor source checks are not globally atomic with journal finalization. Future Diary publication still needs its own current-source/date gate. The request-only receiveResult method remains a low-level offline compatibility primitive; formal wiring must use the ledger-aware persisted entry. This slice is not automatic startup/UI composition, actual App multipart-to-backend parser execution, live cloud/model or complete Beta acceptance.

No phone/album/container/desktop user media, credentials, listener, cloud deployment, paid model, installation, UI/Figma, prompt/language, SDK or 05/07 implementation was used or changed. All images are generated synthetic fixtures and transport is injected in-process. Backend sealed commit remains `4cb36e713a3caec476c8ced15e88a0794099abd1`.

Save independent `app-original-evidence-recovery-20260905` after acceptance and verify private App branch/tag readback. Preserve `app-v02-shared-limits-20260905` and older tags. Rollback is a separate checkout; no reset/uninstall/delete/migration or clearing duplicate guards. Old code ignores the additive receipt directory and retains journal schema refusal semantics. App remote backup and Project local checkpoint are separate facts; no unrelated Project/07 history is pushed.

Next mainline: actual App-serialized multipart consumed by the backend parser under the same sealed synthetic version, then known-source date mapping and existing Figma page wiring in separately recorded slices. Do not skip those gates because receipt/recovery tests passed.
