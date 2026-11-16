# APP107 — Original evidence receipt and persisted recovery input

2026-09-05. `OFFLINE IMPLEMENTATION INPUT / NOT ACCEPTED / NO UI OR LIVE ACTIVATION`.

Input App `2225032bb343de519030cbbcd2a8234f1e78e9de`, private remote checkpoint `app-v02-shared-limits-20260905`; Project input `4dc00283f4e709a0d013dc147a08e68208d27e06`, with reviewed race/discovery clarification `bf10ec8b827acaf10600cb6f45db31fc588817d0`. Full owner decisions and scope remain in Project `04_App/integration_checkpoints/APP-ENG-107_original_package_recovery_input_2026-09-05.md`.

## Objective and non-negotiable boundaries

Reopen the original R1/R2 bundle, frames, ordered source snapshots and original job identity after recreating local stores. Never rebuild evidence, invent a new attempt ID, clear a dispatch guard or POST automatically to recover. Only newly generated synthetic images and injected in-process transport are permitted in this slice. No phone, album, real test media, credentials, live service, listener, deployment, paid model, UI/Figma, SDK, 05/07 source or shared status changes.

## Frozen implementation decisions

1. An immutable schema1 receipt lives outside multipart payload under `ResearchEvidenceReceiptsV1/receipt-<manifest SHA>.json`. It retains original revision, package UUID, session, manifest hash/size, ordered full RawAsset snapshots and budget. No absolute file paths, tokens or image bytes. Local source time/location metadata does not become an upload part.
2. Derive package location from the trusted base, fixed revision directory and UUID only. Reject missing/corrupt/schema-unknown receipts, unsafe paths, symbolic/hard links, altered sources/order/manifest/frames and extra inventory. Preserve exact original bundle bytes; constructors for unchecked evidence parts/payload remain private.
3. Persist the receipt after checkedPayload and before either dispatch claim or POST. Save is locked, bounded, atomic, protected, excluded from backup, flushed and read back. Same-content saves are idempotent; conflicts/errors do not overwrite, remove history or grant retry permission. An orphan receipt is not an attempt record.
4. Bounded single-level journal discovery returns only original manifest keys, with a 4096-record ceiling. Unknown names, non-regular/multiply-linked entries or overflow fail explicitly, not as an empty task list. No recursive media scan, receipt-based identity reconstruction or automatic networking.
5. Status/cancellation by manifest key requires the original validated authorization and journal, but not an intact evidence package. Result receipt requires exact package reopening, all original context parts, and current imported ledger membership. Revalidate around GET and staging writes so changes during awaits stop finalization. No new UUID or authority is inferred from the receipt.
6. Result storage remains staging, not Diary publication. Cross-actor ledger/journal checks do not prove a globally atomic source deletion/publication transaction. Future Diary publication needs a separate current-source gate. Retain request-only receiveResult as a low-level offline compatibility primitive; formal wiring must use the persisted, ledger-aware entry.

## Validation and rollback plan

Independent review, R1/R2 receipt/source/package negative tests, manifest-only integration tests including source deletion during GET and result write, followed by the full existing internal simulator suite, Consumer Release and project guard. Original BE004/BE005 hashes remain read-only inputs. Record actual failures/fixes and evidence in APP108; no test-source-only claims of passing.

Create a new independent `app-original-evidence-recovery-20260905` tag only after verification, atomic non-forced private App push and independent ref readback. Preserve APP106 and older tags. Project local commits are separate from App remote backup; do not push unrelated Project/07 history. Roll back in a separate checkout, without uninstall/reset/delete/migrate or clearing job/legacy claims. Old code ignores the additive receipt directory and keeps its existing journal refusal rules. No phone/true power-loss or complete Beta acceptance is implied.
