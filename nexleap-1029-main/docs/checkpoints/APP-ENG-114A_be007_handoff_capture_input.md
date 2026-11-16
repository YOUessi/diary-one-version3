# APP-ENG-114A — BE007 exact handoff capture input

Recorded 2026-09-05 06:11 CST before implementation. Status: `APP114-A INPUT FROZEN / HANDOFF NOT YET CAPTURED / BACKEND 202 NOT PROVEN / APP114 INCOMPLETE`.

## Why this is a separate rollback unit

APP113 proved only the App's strict V0.2 response-state handling with an injected App response. It did not use a Backend response or prove a Backend `202`. BE007 has since frozen a separate admission-only Backend identity, but correctly stopped before implementation because the APP112 raw multipart remains permanently bound to BE005.

APP114 is one joint gate with two ordered phases. Phase A creates and archives one new exact four-file request handoff under the BE007 identity. After 07 saves a superseding selection checkpoint and proves BE007 admission, phase B makes the App consume the Backend's original response bytes. APP114 is complete only after phase B. This input authorizes phase A only.

## Accepted rollback baseline and outer Project binding

- App repository `Nexleap-Tech/diary-one-ios-0901`, branch `codex/app-job-recovery`, accepted commit `dd4a6a42b8a6beac6fcd930e6d2e2c4595867001`, tree `588d1a77ef751031b57f504393d8132deec89879`, parent `de912a0dadcd9173b9bea383f25cdcc22b2c72f8`.
- Current App rollback tag `app-v02-injected-state-machine-20260905`, annotated tag object `e8bfcad64f3f2b83c4680b0099205bc2c564e61b`, peeled to `dd4a6a42b8a6beac6fcd930e6d2e2c4595867001`. Its branch, commit, tag object, peeled commit, and acceptance blobs were already read back from the authorized private remote.
- Project repository `Nexleap-Tech/diary-one-project-0901`, APP113 publication commit `caf3279a1884141b11447534d6abffcd149eb18b`, tree `e5b2bb5e01e5ac9235cdd99ff9158ea438b148e3`, parent `241d2eb7ce7946d0445f1749c3e32c9b7981d2a9`.
- That Project commit changes exactly `04_App/README.md`, `04_App/integration_checkpoints/APP-ENG-113_v02_injected_state_machine_publication_acceptance_2026-09-05.md`, and `04_App/integration_checkpoints/evidence/APP113_v02_injected_state_machine_publication_2026-09-05.json`.
- Project annotated tag `app-eng-113-v02-injected-state-machine-published`, tag object `a7a3d83513891d00f1f2967ec3b4359967228b06`, peeled to `caf3279a1884141b11447534d6abffcd149eb18b`. The commit and tag were already read back from the authorized private remote; the commit API was refreshed immediately before this checkpoint.

Any baseline mismatch before phase-A implementation requires a new superseding input checkpoint. Neither this document nor later evidence may silently rewrite accepted history.

Current protected implementation fingerprints are:

- `DiaryOneProductIntegration/JobServiceClient.swift`: SHA256 `522c6cfea356c199f8f8d5c4a63e2081ac0a2095c234c1e7e77749694858c996`;
- `DiaryOneProductIntegration/JobServiceWire.swift`: SHA256 `f6bc3d524be2973cc40455c6e8c2942c40c9bedf475cea6cb57fc182e8eaa089`;
- `DiaryOneProductIntegration/ResearchHTTPTransport.swift`: SHA256 `cd1d85efed58b3c4f62e7318d4df25df6f92b43b9e84ddddc3a4a9d2468df949`;
- `DiaryOneProductIntegration/ResearchEvidencePackageBuilder.swift`: SHA256 `6edefc9a0d73c58f8db15c4ff617db8e813ffac8c1bace279b57afe4e7bb461a`;
- `DiaryOneProductIntegration/X02V041ResearchAdapter.swift`: SHA256 `04b8b1971ff70a2b67c186397d4ea8377988e29bcd904c1aa28ff5c7f5f17f31`;
- `DiaryOneProductIntegration/ResearchEvidenceIO.swift`: SHA256 `e6ca1e270702a49eeff3f87e74fe0766b0a78b2db836e648ce837922822aaab3`;
- `DiaryOneProductIntegration/ResearchEvidenceRenderer.swift`: SHA256 `b43688db109517ef919f79d14d6d9d4ebafc345b87fb9af04b1da6fac1152229`;
- `DiaryOneProductIntegration/ResearchAlgorithmRevision.swift`: SHA256 `d4d9fc457c8842ff1ad9f565bc4858c7cca95dfab1376c3a745751a9fcf62ad6`;
- `DiaryOne/Data/FileRawAssetStore.swift`: SHA256 `255230ec8af66610e962a045b78c234da13bfa65e038bfd41f5507f6d98f0e7d`;
- `DiaryOne/Domain/RawAsset.swift`: SHA256 `7bce78192e8e086c66e3487be4cfad9666a579e2842b0543026daff199efa8ec`;
- `DiaryOne.xcodeproj/project.pbxproj`: SHA256 `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`.

The phase-A wrapper must verify these before capture. Any drift closes the gate until a superseding input is accepted.

## Frozen BE007 identity and service-info bytes

BE007 source authority is Project commit `241d2eb7ce7946d0445f1749c3e32c9b7981d2a9`, tree `cda5b54a6b67fa8f488b529d5f040351ce29dcf8`, annotated tag `be-eng-007-app112-synthetic-admission-input`, tag object `1dbff482d93e5383a432031263724c02106f96bc`.

- contract: `diary_one_jobs_draft_v0.2`;
- processing profile: `be007_app112_synthetic_admission_v1`;
- principal: `be007-app112-synthetic-principal-001`;
- service scope: `be007-app112-admission-scope-001`;
- deployment: `be007-app112-offline-admission-001`;
- Backend-only store identity: `be007-app112-synthetic-admission-v1.sqlite3`;
- App capture origin: `https://app114-be007-capture.invalid`;
- algorithm revision: `r2`; bundle version: `DIARY_ONE_APP_LIBRARY_BUNDLE_V04`;
- algorithm source SHA256: `f27855e67c4aca3b010c012a66ea0bf1ec2b4c6018d1b8800c6d26245b9bc138`;
- input schema SHA256: `217eae77733df52bf50505525a70a9e0cf754f69c59d68055afb471a81d99726`;
- result schema SHA256: `10f8c36cc0548873cc7a1c88cd8216da167fbb6f05ac9bd83768f61729679b13`;
- profile maximum result bytes: `1,048,576`;
- service-info source path: `07_Cloud_Backend/contracts/fixtures/service_info_be007_admission_v0.2/service_info.valid.json`, 703 bytes, SHA256 `ea509a4c52479704f481a7fc23e0f48aba1ad85268624b7a1ce9fcc1daf530a5`, Git blob `51717b660a2017e6ab86060095a86f09c6d31f23`;
- service-info inventory: 684 bytes, SHA256 `11d6c5a5b8dff02ebd80cd34bf9c4d55564180a1be4679d661338f72bf1a6eeb`;
- input profile: 8,223 bytes, SHA256 `5f928bbc7a0c27d4d06263e7bc5777ab7d8f10bf656544d915a4be88eab5cc48`.

That 8,223-byte BE007 file is an admission input-contract artifact, not a runtime algorithm-profile hash. The test metadata and host exporter must separately record and verify every authorization value above, including the result schema and result byte cap even though neither is serialized into `request_context`.

The App test may contain a byte-identical bundled copy of the 703-byte service-info solely so the simulator does not depend on another checkout. The host gate must compare that copy to the exact Project source bytes and hash. It must never JSON-reencode or treat `accepting_jobs=true` as proof that a Backend exists.

The exact fixture hash proves that this capture used the recorded deployment and single accepted profile. It does not prove that the production client generally pins `deployment_id` or requires the profile array to contain no additional profiles: current preflight validates deployment syntax and requires the target profile to be present, but does not persist an expected deployment identity or require an exclusive list. Phase A must not expand `JobServiceAuthorization` or migrate journals to close that separate product-hardening question.

## APP112 seed bytes that must remain exact

The committed APP112 archive is `docs/checkpoints/evidence/APP-ENG-112/AppSyntheticMultipartHandoffV1-3539a91d-3939-45c2-a32c-f7c6c4954db1/`:

- generator commit `811658a70e0aa54ccd3b25807e91b8dbd56bb9ee`;
- APP112 acceptance commit `292804ae5142aed69001036168790c16dc24bba9` and annotated tag `app-v02-multipart-parser-gate-20260905`, tag object `373064c99a2c78ab974c1a4aae212d7769cce021`, peeled to the acceptance commit;

- old raw request: 31,456 bytes, SHA256 `1c5a64f371c560651f1ca64cc02120d47a55efed25465d5c0c07ea3fdf58b47b`;
- old content type: 79 bytes, SHA256 `21cc315599ae73b0c1d79200fe55bfa9fe64643a73c499657f04131238e242b8`;
- old metadata: 2,886 bytes, SHA256 `c56d3e67783d77e8dcb18b7028651821d08d60aba7889db7081b224a40597f75`;
- old inventory: 574 bytes, SHA256 `16fe4429489bd35edb71a3ce71aa17c2bdee20dae97f9e062329b97f25854401`;
- old context: 920 bytes, SHA256 `b6c2fcf91762b6f205c08adf8d5de0110598cdd812e94609e1085ce9b07f4283`;
- old client attempt: `3539a91d-3939-45c2-a32c-f7c6c4954db1`.

The committed evidence blobs are request `ad21fe40d62dca830514dcffd7b9b58f768929e9`, content type `9920244919cfd005fc0b11451887fbb59a53df94`, metadata `4b80a80786f279cf64969c120f15373b2c004eb5`, and inventory `578f8cb162aa395b45037acfd8a7ceca6dc78f07`.

Only the following payload seed crosses into the new capture, after strict extraction and byte verification:

- `bundle.json`: 2,550 bytes, SHA256 `71afec05970241de7b88cbd80fc8b2d530a4c8258ec8766bc05a71bcf6a555ef`;
- `evidence/asset_b885819d-646f-4639-95b7-7189cc6e4a48/frame_00.jpg`: 13,581 bytes, SHA256 `40f1f7187f96a1a16c6bb4c274023d26e5974b59d546f83523e41cecce40adbe`;
- `evidence/asset_f704711b-aef8-43bc-bbc9-57a738468bb0/frame_00.jpg`: 13,581 bytes, SHA256 `578821aaac4778a3fc56c1ce8ce0faf81ca8fb9f9debea87d7ce421f2faabfcd`.

The payload is exactly 29,712 bytes, 2 assets, 2 frames, and 3 input parts in the manifest order. The source asset IDs stay `b885819d-646f-4639-95b7-7189cc6e4a48` then `f704711b-aef8-43bc-bbc9-57a738468bb0`. Their test-only 20×20 solid-color JPEG originals must match 861 bytes and SHA256 `8a000e0c7b257f26891f83f56b90503a93e7666ca686ba5b61b8257d7acc2f5a` then `0474e5db31f548843ae6f50951374fdbbf933976579e176f7007db4635481423` before they may establish an isolated receipt ledger.

The old full request is a required negative control: it remains BE005 `422 / 1 REJECTED Attempt / 0 Job` and must be BE007 `409 SERVICE_IDENTITY_MISMATCH / 0 Attempt / 0 Job`. It may not be relabelled, patched, or submitted as the new positive wire.

## Authorized phase-A implementation

Phase A may change only the following listed paths or exact output path classes:

1. a new filesystem-synchronized XCTest that reads bundled byte-identical APP112 request and BE007 service-info fixtures;
2. a new exporter and one-command simulator wrapper that validate the clean committed generator, exact Project/App inputs, selected xcresult, closed-world output, and exclusive destination;
3. the three byte-identical test fixtures required by the simulator bundle;
4. one immutable four-file handoff directory containing `request.multipart`, `content_type.txt`, `meta.json`, and `inventory.json`;
5. phase-A validation, unit summary, acceptance documentation, and later Project publication records.

The test must strictly parse the old request, verify the old BE005 context and every frozen payload byte, construct an isolated temporary package and matching test receipt, then use the existing production path `ResearchEvidencePackage.reopen -> checkedPayload -> JobServiceContext.make -> JobServiceClient.preflight -> JobServiceClient.submit`. The private `ResearchEvidencePayload` and `ResearchEvidencePart` initializers remain `fileprivate`; no production source edit or Xcode project edit is expected.

The receipt must be created only by encoding a test-owned mirror Codable seed and decoding that JSON through `JSONDecoder.decode(ResearchEvidenceReceipt.self)`. Its revision is `r2`; its package/session identity comes from the exact manifest session `cc6c5fdf-026b-4af6-8280-3cb320924e7f`. The isolated package's final directory component must be canonical `UUID.uuidString`, `CC6C5FDF-026B-4AF6-8280-3CB320924E7F`, beneath a temporary root first normalized with `resolvingSymlinksInPath()`. No unchecked factory or initializer visibility change is allowed.

The bundled inputs are a byte-identical APP112 raw request, its exact content type, and the exact BE007 service-info. `DiaryOneTests/ResearchFixtures/.gitattributes` may add only `*.multipart -text` and `*_content_type.txt -text` for these byte-bound fixtures; its existing JSON rule remains authoritative. `docs/checkpoints/.gitattributes` may add exactly `content_type.txt -text` for archived handoffs. If Xcode does not copy the new binary fixture through the existing filesystem-synchronized resource group, stop and record a superseding input; do not hand-edit the project directory structure to force it.

The new capture must create a fresh client attempt UUID, fresh BE007 context, fresh multipart boundary, fresh body, and corresponding new content type. All five must differ from APP112. An injected in-process transport returns only the exact frozen service-info on GET, captures exactly one production-built POST, and throws a sentinel before any POST response exists. It must record `post_response_fabricated=false`, `backend_response_used=false`, `backend_202_proven=false`, `network_performed=false`, and `credentials_exported=false`.

The host exporter must reject symlinks, hard links, unexpected files, drifted sources, duplicate JSON keys, noncanonical metadata, malformed multipart, credential-like bytes, any response artifact, overwrite attempts, and any output not produced by exactly one passed selected test. It must not rerun the evidence builder, rerender a frame, reencode the manifest/service-info, read a cross-repository absolute path from the simulator, or assume semantically equivalent JSON is byte-equivalent.

The handoff directory is closed-world and contains exactly four regular, non-symlink, single-link files. Its final `inventory.json` is self-excluding: it lists exact hashes for only `request.multipart`, `content_type.txt`, and `meta.json`. `meta.json` must not contain an inventory hash. This prevents a recursive metadata/inventory hash cycle.

## Acceptance, claims, and ordering

Run `xcodebuild -list` before the smallest selected test. After one immutable handoff has been chosen, run the full committed `DiaryOneTests` gate, Consumer Release, project-file guard, and BE004/BE005 provenance checks. Record failed attempts separately; never replace an already-selected handoff in place.

The only phase-A success claim is:

`APP114-A HANDOFF CAPTURE PASS / BACKEND 202 NOT PROVEN / APP114 INCOMPLETE`

Implementation may not begin while these two input files are uncommitted. It unlocks only after they are the exact scope of a dedicated commit, an annotated `app-be007-handoff-input-20260905` tag has been added without moving any old tag, both branch and tag have been non-force pushed, and the private remote branch commit, tag object, and peeled commit have been read back exactly. Phase-A acceptance must bind that input commit/tree/tag object again and use a new annotated tag `app114-a-be007-handoff-capture-20260905` with exact private-remote branch/tag/blob readback.

The phase-A tag is a capture-reproduction and repository checkpoint, not a product-feature release. Because phase A changes no production source, product behavior rollback authority remains `app-v02-injected-state-machine-20260905` even after capture acceptance.

Only after phase-A handoff publication may 07 add its superseding selection checkpoint and implement BE007. BE007 may then prove only offline `202 -> 1 ACCEPTED Attempt / 1 QUEUED Job -> reopen -> exact replay 200 same Job`, with zero claim/worker/algorithm/model/network/listener/cost. Phase B must consume the Backend's exact original `202` and recovery GET bytes without issuing a second App POST. Only phase B may complete APP114. Worker/R2/result/Diary publication belongs to BE008/APP115.

## Explicit exclusions and rollback

This phase does not authorize or prove Backend parsing, `202`, Attempt/Job persistence, replay, worker/R2 execution, result retrieval, Diary/Your Story publication, live HTTP/TLS/auth/cloud/listener, real media/phone/Photos/App-container/desktop-media access, credentials, provider API/model calls, cost, UI/Figma/composition, SDK/Firmware, prompt/language changes, date/location interpretation, performance/power-loss testing, complete Beta, or Production readiness. Repository backup may use GitHub network and must be reported separately from product/backend network.

Rollback uses a separate checkout or a later scoped revert. Never reset the shared worktree, move/delete an existing tag, rewrite accepted evidence, delete receipt/journal/handoff/Diary/Your Story/user data, uninstall the phone App, or assume code rollback cancels a remote effect. Every later change to this contract must be an additive superseding checkpoint.
