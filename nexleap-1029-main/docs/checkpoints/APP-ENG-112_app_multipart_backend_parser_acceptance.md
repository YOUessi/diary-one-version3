# APP-ENG-112 — App multipart to Backend parser joint acceptance

Recorded 2026-09-05. Status: `STRUCTURAL JOINT GATE PASS / PROFILE ADMISSION EXPECTED NOT ACCEPTED`.

This checkpoint accepts one narrow compatibility result: the original multipart bytes produced by the committed App V0.2 production request path were consumed unchanged by the committed Backend production parser. The parser passed. The existing BE005 exact-nine-fixture profile then returned the expected `422 EVIDENCE_INVALID`, leaving one `REJECTED` Attempt and zero Jobs. This is deliberately not algorithm execution, live API connectivity, queue admission, or Production readiness.

## Frozen inputs and implementation

- Owner-approved Project input: `47e0332fbdb06b0db5c7eefbe045115142d51f67` (APP111).
- App generator commit: `811658a70e0aa54ccd3b25807e91b8dbd56bb9ee`; parent and prior rollback authority: `a3e1c931936c7f5b546a45777f60e5028e5e2c24` / `app-original-evidence-recovery-20260905`.
- Backend verifier commit: `3c8d2df69d82e4e0b0ee3d276053bed547d57cc3`; parent / prior production authority `4cb36e713a3caec476c8ced15e88a0794099abd1` / `be005-v02-wire-r1`; annotated tag `be006-app-v02-handoff-verifier-r1`, tag object `78b772e78fe4aa249fad5a90a96afb5b14a715b8`.
- Sealed algorithm package candidate `codex_app_20260904_r2`: archive SHA256 `86a4adfd143e832c1c4897f23f99fe88563f2ef1bb3625ef3a010612d512c6be`, package input-schema SHA256 `217eae77733df52bf50505525a70a9e0cf754f69c59d68055afb471a81d99726`, and package profile SHA256 `517167650043b32179a15b1eebcbe96b38cfdc456cc97777f65adff3536f5bc0`. The package profile is distinct from the BE005 request-admission processing profile SHA256 `4c64b0eb3150a0a107a440df607b7be0c13c9bb6eab6ef77091e2233a5c7d7d0`; neither may substitute for the other.
- The App implementation commit adds only one synthetic XCTest, one strict host exporter, one wrapper, and APP111 documentation. Production App sources, App composition, UI, persistence, Xcode project structure, Backend parser/service/policy, and algorithm sources were not edited.

The exporter fails closed if the APP111 `JobServiceClient`, `ResearchHTTPTransport`, `ResearchEvidencePackageBuilder`, or Xcode project fingerprints drift. It requires a clean committed HEAD, one passing selected test, two 20x20 generated solid-color JPEGs, two unique frames, three input parts, four multipart parts, exact attachment provenance, no credential markers, and a write-after-readback match. It never reads the phone, Photos, an App container, desktop media, an existing Diary, or Your Story.

## One immutable handoff

The accepted run was created once under `/private/tmp/DiaryOneAPP111-Handoff.GaA67v`; neither the Backend nor this archive rebuilt it. Its client attempt ID is `3539a91d-3939-45c2-a32c-f7c6c4954db1`. The exact four-file package is retained at `docs/checkpoints/evidence/APP-ENG-112/AppSyntheticMultipartHandoffV1-3539a91d-3939-45c2-a32c-f7c6c4954db1/`, with `*.multipart -text` so Git never applies text conversion.

- `request.multipart`: 31,456 bytes, SHA256 `1c5a64f371c560651f1ca64cc02120d47a55efed25465d5c0c07ea3fdf58b47b`.
- `content_type.txt`: 79 bytes, SHA256 `21cc315599ae73b0c1d79200fe55bfa9fe64643a73c499657f04131238e242b8`.
- `meta.json`: 2,886 bytes, SHA256 `c56d3e67783d77e8dcb18b7028651821d08d60aba7889db7081b224a40597f75`.
- `inventory.json`: 574 bytes, SHA256 `16fe4429489bd35edb71a3ce71aa17c2bdee20dae97f9e062329b97f25854401`.

The App archive was compared byte-for-byte with the same temporary handoff after copying. The package declares `user_media_used=false`, `network_performed=false`, `credentials_exported=false`, and `post_response_fabricated=false`.

## Backend joint gate

BE006 decoded the same raw body and Content-Type with the production `decode_multipart`, then passed those same bytes to `V02OfflineService` in an isolated temporary store. Root verification and an independent 07 verification both bound the same App commit, inventory hash, request hash, and Backend commit.

Result: `WIRE_PARSER_PASS_PROFILE_ADMISSION_NOT_ACCEPTED`. Observed: two assets, two frames, 920 context bytes, 2,550 manifest bytes, 29,712 input bytes, and 31,456 request bytes. The service returned `422 EVIDENCE_INVALID`; the only Attempt was `REJECTED` with `job_id=null`; Jobs, results, stored bytes, queued/running/completed states, worker runs, algorithm calls, model calls, listeners, and network calls were all zero. The input was not re-encoded and was not copied into either receipt.

The canonical acceptance receipt is the independent 07 run under `/private/tmp/DiaryOneBE006-Gate.FuWZ6s/receipt`; its `receipt.json` SHA256 is `b4d9ddf12a7c2b8f6f8d7869e1ea74691b6bd2fede2ef686e5660078b0eaecdd` and its self-excluding `SHA256SUMS.json` SHA256 is `203fafd9e5e0d2af9b843fdcf7149233107964758b9013ba9d44ab1fe4c0a544`. A separate root diagnostic receipt has the same material result but a different `generated_at`, so it is explicitly non-canonical and not byte-identical. Project commit `bdc507a249edc46cfe0d81de92feab4e041d00d4` durably stores the canonical receipt at `07_Cloud_Backend/integration_checkpoints/evidence/BE006/receipt/` and its 33/33 targeted-test report (SHA256 `8aa80b23493eb1af4c5038c87c26e99bd63f1a1e1c7731c5cb4cae0cb399f60f`) without duplicating the request bytes. Final cross-repository publication binding remains for Project APP112.

## Regression and retained failures

The committed App passed the full `DiaryOneTests` suite on the booted iPhone 16 Pro iOS 18.3.1 simulator: 817 expanded cases / 350 test methods, zero failures, skips, or expected failures. Consumer `DiaryOne` Release compiled, BE004/BE005 provenance passed, and the project guard retained `DiaryOne.xcodeproj/project.pbxproj` SHA256 `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`. The exact test summary is `APP-ENG-112_unit_summary.json`, SHA256 `1a29af982f425e14f0ef3df29d212c986223734214656e08336475402d7f4b71`.

Failure history is retained: the first Backend invocation used Apple's Python 3.9 and stopped while loading the existing type-union syntax, before argument parsing, handoff consumption, or receipt creation. The same App package was then verified with the bundled Python 3.12.14 runtime; it was not regenerated to hide the environment error. Earlier pre-commit generator smoke failures remain in APP111.

## Publication, exclusions, and rollback

Local structural evidence is complete; private GitHub publication is still pending at the time this non-recursive file is written. The planned independent acceptance tag is `app-v02-multipart-parser-gate-20260905`. Final App commit/tag object/private branch and tag readback plus the Project/07 durable receipt bindings belong to Project APP112; earlier tags are never moved. Rollback means opening the prior tag in a separate checkout or appending a scoped revert. Do not reset this shared worktree, uninstall the phone App, delete journals/receipts/Diary/Your Story, or assume source rollback cancels a remote task.

Explicitly excluded: 202 admission, queued job execution, R2 worker/result retrieval, algorithm output, Diary publication, live HTTP/TLS/auth/cloud deployment, real media or phone testing, UI/Figma changes, SDK/Firmware, prompt/language/model-quality/cost evaluation, durability/power-loss testing, complete Beta acceptance, and Production readiness. The next admission stage must create and review a new policy/profile; it must not weaken or relabel BE005.
