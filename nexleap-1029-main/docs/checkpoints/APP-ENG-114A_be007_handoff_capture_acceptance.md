# APP-ENG-114A — BE007 exact handoff capture acceptance

Recorded 2026-09-05 07:02 CST. Status: `APP114-A HANDOFF CAPTURE PASS / BACKEND 202 NOT PROVEN / APP114 INCOMPLETE`.

This checkpoint accepts phase A only. The App reconstructed the already accepted APP112 synthetic payload, passed it through the existing production request path under the frozen BE007 identity, and captured one exact multipart POST before any POST response existed. It did not call a Backend, receive a Backend response, prove HTTP 202, run an algorithm or model, or use user media.

## Frozen history and rollback chain

- Product-behavior rollback authority remains annotated tag `app-v02-injected-state-machine-20260905`, tag object `e8bfcad64f3f2b83c4680b0099205bc2c564e61b`, peeled commit `dd4a6a42b8a6beac6fcd930e6d2e2c4595867001`.
- APP114-A input is commit `b979cb68efb8012b6ee8e8384d9ba97f88666da3`, tree `f320c3c932dc131565af27467673a74b7c866375`, annotated tag `app-be007-handoff-input-20260905`, tag object `2936b17b07c70781ca74529f9c60094e7a77596d`. Its branch, tag object, peeled commit, input documents, and blobs were read back exactly from the authorized private remote before implementation.
- The capture implementation is commit `d73ebc7e27682a86ec66b19b04cdd83cc152396f`, parent `b979cb68efb8012b6ee8e8384d9ba97f88666da3`, tree `9bd2a046ace6fdff9dbbe2ef33a801194786d9f5`.
- That implementation changes exactly eight authorized test, fixture, attribute, and script paths. It changes zero production source files and does not modify `DiaryOne.xcodeproj/project.pbxproj`.
- This acceptance record is deliberately non-recursive. Its own final commit, tree, annotated tag object, private-remote branch readback, tag readback, and committed evidence blobs must be bound by the outer Project APP114-A publication checkpoint. The planned immutable tag is `app114-a-be007-handoff-capture-20260905`.

No existing commit, evidence file, or tag is rewritten or moved. Rollback is a separate checkout of a recorded tag or a later scoped revert; never reset the shared worktree or delete receipt, journal, handoff, Diary, Your Story, or user data. The APP114-A tag is a capture/reproduction checkpoint, not a new product-feature release.

## What was generated

The selected test strictly parsed the committed APP112 request, verified its old BE005 identity and every payload byte, rebuilt only an isolated test receipt through public decoding, and used the production path:

`ResearchEvidencePackage.reopen -> checkedPayload -> JobServiceContext.make -> JobServiceClient.preflight -> JobServiceClient.submit -> injected capture sentinel`

The injected transport served the exact 703-byte BE007 service-info fixture on one GET and captured exactly one POST. It created no URLSession or listener. The new request has a fresh attempt UUID, context, boundary, body, and content type; the manifest and two frame payloads remain byte-identical to APP112.

- client attempt: `427f134d-d535-46ca-8ab8-904d14712ad5`
- boundary: `DiaryOneJobs-9B7C120A-C6C7-4D86-8673-77D7FAD3C242`
- request context: 946 bytes, SHA256 `88a2ef3ae741224f87080fde60068e79d999519a08fa910a34291def16f16e8e`
- identity: contract `diary_one_jobs_draft_v0.2`, profile `be007_app112_synthetic_admission_v1`, principal `be007-app112-synthetic-principal-001`, scope `be007-app112-admission-scope-001`, deployment `be007-app112-offline-admission-001`
- payload: 29,712 bytes; one 2,550-byte manifest plus two 13,581-byte frames; 2 assets, 2 frames, 3 input parts, 4 multipart parts
- capture facts: one service-info GET, one jobs POST, no POST response, no fabricated response, no Backend response, no network, no credentials, no user media, and no rerender or re-encoding

The immutable handoff directory is `docs/checkpoints/evidence/APP-ENG-114/AppBE007SyntheticMultipartHandoffV1-427f134d-d535-46ca-8ab8-904d14712ad5/`. It contains exactly four regular files; its inventory intentionally excludes itself and metadata does not reference the current APP114-A inventory. The metadata does retain the correctly labelled APP112 source-inventory hash as provenance.

The frozen input used the broad phrase `meta_contains_inventory_hash=false` while explaining that the rule prevents a recursive metadata/current-inventory hash cycle. This acceptance resolves that wording according to its stated purpose: it means the metadata may not bind or hash the current APP114-A inventory. The labelled APP112 source-inventory hash proves the immutable seed provenance, cannot participate in the current inventory cycle, and does not expand implementation scope. Removing that source hash would weaken traceability and is not required by the cycle-prevention invariant.

| File | Bytes | SHA256 | Git blob |
| --- | ---: | --- | --- |
| `content_type.txt` | 79 | `eea1cb67f2c24a0838d5cac6d5eef0f64d1e1b365ac1387a4a971a157d2a8d7f` | `06dbdc548de7e803ab53018cafb1f927561d7468` |
| `inventory.json` | 580 | `873e2841c11257c4924ec6a2a2e62acca1ec9c3f4fe5ac0c5f9e8a93edcf4ddb` | `22e46201fb41d4ea89572544fc0935e81db2f044` |
| `meta.json` | 10,873 | `4f21d0f3e27260d9ce1066e0282122fc6405116cfcb329144673e353c066f049` | `55c728967a4e1daaef90fd58ff34b93b1a46a00d` |
| `request.multipart` | 31,482 | `339f51f0414912ed95507151a9af70032a1a27357d7393850c928abdc01c804f` | `856dfc14e0a6da8fafecfaa01aadc726ac26576f` |

Git attributes mark all four serialized artifacts `-text`, preventing line-ending conversion. The App-side exporter also rejects symlinks, hard links, unknown files, overwrite, duplicate JSON keys, identity drift, source-history drift, malformed multipart, credential-like bytes, and response artifacts.

## Test and review evidence

The canonical capture ran after the implementation commit from `/private/tmp/DiaryOneAPP114A-Handoff.yXYedS`. Only `APP114BE007MultipartExportTests/testExportExactAPP112PayloadUnderBE007Identity` ran: 1 passed, 0 failed, 0 skipped, 0 expected failures. Exactly three XCTest attachments were selected:

- producer metadata `589070DF-3B15-4370-B6E6-95E66CB9DF4B`;
- content type `85F39597-738F-427A-87BC-ACE272D85913`;
- raw request `D5B1B3CC-BCE2-47E0-9352-ED0EFD239401`.

The exporter selected exactly one canonical handoff and explicitly recorded `full_suite_capture_artifact_selected=false`. The durable lightweight selected-run records are under `docs/checkpoints/evidence/APP-ENG-114/AppSelectedCaptureGateV1-d73ebc7e27682a86ec66b19b04cdd83cc152396f/`.

The subsequent complete gate ran from the clean committed implementation and passed on iPhone 16 Pro iOS 18.3.1 Simulator: **823 expanded cases / 356 test methods, zero failures, skips, or expected failures**. Consumer `DiaryOne` Release compiled, the Xcode project guard passed before and after the selected capture, and BE004 38-resource plus BE005 126-resource provenance gates passed. `APP-ENG-114A_unit_summary.json` is 1,149 bytes with SHA256 `5f2d2af99359a5fb3eacfc5d7f282c9c52511d64bbade461269cb8d3d7b16326`; the full lightweight gate archive is under `docs/checkpoints/evidence/APP-ENG-114/AppFullGateV1-d73ebc7e27682a86ec66b19b04cdd83cc152396f/`.

The staged scope contains exactly 28 new APP114-A documentation/evidence paths and no production or Xcode-project path. A complete `git diff --check` reports only the source-preserved blank final line in the two byte-exact `schemes.log` copies; the check passes with those two raw evidence logs excluded. The logs were not normalized because retaining their recorded hashes is more important than rewriting machine evidence for presentation.

Failure history is retained. First, a restricted execution attempt could not connect to CoreSimulatorService; the unchanged code passed with authorized local simulator access. Second, the precommit exporter dry-run rejected a transposed pair of characters in the recorded APP112 inventory SHA; only that test constant was corrected, after which the selected and full committed gates passed. Neither failure touched production code, user data, a Backend, or network state.

Three independent implementation and final-archive reviews converged on GO with zero remaining P0, P1, or P2 issues. They independently checked contract wording, four-file integrity, canonical selection, all recorded hashes and Git blobs, the 823/356 test counts, exact Git scope, sensitive-data exclusions, and rollback/publication semantics.

## Exact scope and next gate

This phase proves only that the App can deterministically construct and preserve one exact BE007-compatible synthetic request. It does not prove Backend parsing, HTTP 202, Attempt/Job persistence, replay, claim/worker/R2 execution, result retrieval, Diary/Your Story publication, live HTTP/TLS/auth/cloud/listener behavior, real media/phone/Photos/App-container/desktop-media use, credentials, provider API/model calls, cost, UI/Figma/composition, SDK/Firmware, prompt/language, date/location, performance, power-loss durability, complete Beta, or Production readiness.

After this phase-A commit and tag are published and read back exactly, the `07_Cloud_Backend` task may add a superseding selection checkpoint and consume these exact four files. BE007 may prove only offline `202 -> 1 ACCEPTED Attempt / 1 QUEUED Job -> reopen -> exact replay 200 same Job`, still with zero worker/model/network execution. APP114-B must later make the App consume the Backend's original response bytes without issuing a second POST. Only phase B can complete APP114. Worker/R2/result/Diary publication remains BE008/APP115.
