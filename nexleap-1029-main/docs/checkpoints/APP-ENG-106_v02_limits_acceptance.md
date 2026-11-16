# APP106 — Shared V0.2 limits and original response acceptance

2026-09-05. `OFFLINE V0.2 PREFLIGHT / GET / LOCAL REQUEST LIMITS PASS; NO LIVE OR UI ACTIVATION`.

APP105 input App `bc7884dc81df9b969b8b20f2f5a40ffd4656adc2`; Project input `caf681135dbff71256f98d09d9c951d6cdaa6c2f` plus journal-version safety decision `4e52abac0aeb95d71884e15695e6719194da003d`. Backend sealed `4cb36e713a3caec476c8ced15e88a0794099abd1` remains unchanged.

## Tested implementation

- Explicit V0.2 nine-field service limits, raw-integer/duplicate-key/exact-key validation, Int32 range and four cross-field relations. V0.1 seven-field behavior and original BE004 four-field expected refusal remain covered; unknown configured versions fail before transport.
- Separate raw manifest, request-context, input BLOB, counts and full multipart body budgets, with inclusive boundaries and existing tighter local caps. No selected media is removed to fit. Queue/active fields are not aliased; actual server capacity cannot be inferred by the App.
- Original `profileMaxResultBytes` is immutable and persisted; V0.2 requires it and preflight must match. Result descriptors use the smaller original profile/local 12MiB cap. A changed client cap cannot recover the original journal and emits zero requests.
- Journal schema 2 protects all explicitly capped records from old readers that would ignore the new field. Historical V0.1/nil/schema1 records still reopen; wrong schema/field combinations fail without migration or deletion. Shared manifest-key dispatch guards remain intact.
- Original BE005 once-encoded wire responses and raw result bytes are consumed without re-encoding. Nine original task identities survive queued/completed transitions, result staging and new store/coordinator instances. Incomplete and eligible content remain distinct; no Diary or Your Story publication.
- Three narrow Git-attribute files disable text conversion for sealed schemas, test JSON and machine evidence. Five read-only sample checks with core.autocrlf=true matched original Git blob hashes; no object was written by that check.

Archival check note: the first staged whitespace check rejected terminal blank lines in the unchanged BE005 profile and V0.2 shared originals. No commit or tag had been created. Their pinned hashes require retaining those bytes, so only `BE005_profile.json` and `V02ServiceInfo_*.json` receive `whitespace=-blank-at-eof`; source-code checks and every original-byte hash gate remain active. No fixture was formatted to satisfy a generic style check.

## Actual validation

**751 expanded cases / 332 methods; zero failures, skipped or expected failures. Consumer Release and Xcode project guard passed.** Added 98 cases / 16 methods: BE005 46 + V0.2 limits 52. All existing R1/R2/BE004 tests remain included. First full build/test run passed; known throwing-expression macro risk was corrected during static review before compilation, without changing assertions.

Gate directory `/private/tmp/DiaryOneJobRecovery-Gate.oyGzQE`; command `bash scripts/test_job_recovery_simulator.sh 5533BC47-F129-4D4B-9187-8301DF2AEC4D`. Same selected iPhone 16 Pro simulator, iOS 18.3.1. Project file SHA remains `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`.

Durable summary `APP-ENG-106_unit_summary.json` SHA256 `c3dadd2c4a660c9a726a383412f2b7ed321cc8ae69fa443b01824577e0fa8fa1`; original-resource receipt `APP-ENG-106_be005_provenance.json` SHA256 `352e6b45bc2505b76fed7ab18ef6fce83f2d4ca4b20f1f3107935802004002f5`. Unit log SHA256 `5b32c6136174736d1d2addba11ab95b5049970ee14d32aa53e27ac763a8528b8`.

126 new copied JSON resources / 553,949 original bytes: 99 scenario files, BE005 manifest/profile, shared 24 files plus its manifest. The backend's 132-file full inventory and 63 response byte bindings were independently verified read-only. The App JSON subset includes no JPEG or archived multipart request. Normal validation now runs both BE004 and BE005 provenance gates before compiling.

## What this does not prove

The App accepts BE005 preflight and GET response bytes, closing the specific V0.2 decoder mismatch. Original POST/replay responses are archived and hash-checked only; App-built POST has not been consumed by the actual backend parser in this slice. Request-size tests use the public evidence builder with newly generated color images and an explicitly separate `app105_capacity_boundary_fixture_v1` mock profile, not a rebound BE005 execution. No payload-constructor protection was weakened.

All transport is injected in-process; no URLSession, listener, real credentials, phone/album/container/desktop media access, device install, cloud deployment, paid model, purchase, prompt/language/Figma/SDK change occurred. Backend/algorithm production source is untouched. HTTP/TLS, real-model quality, true power-loss durability, original-package startup discovery, dates, UI composition and complete Beta remain unaccepted.

## Reversible boundary

Save an independent `app-v02-shared-limits-20260905` tag, preserving `app-be004-original-exchange-20260905` and earlier tags. Final output commit, tag object and private App remote readback are captured in Project APP106 after commit. Project local checkpoint and App remote publication are separate facts.

Rollback in a separate checkout; do not reset the shared worktree, uninstall, delete new journals/data or clear dispatch guards. Older code should refuse schema2 journals, not reinterpret their limits. Returning to old code does not cancel a remote job or undo costs. Next mainline slice: persistently locate the original evidence package without rebuilding frames or changing task identity; keep UI/live activation separate.
