# APP104 — Original BE004 recovery acceptance

2026-09-05. `OFFLINE ORIGINAL-RESULT RECOVERY PASS / NO UI OR LIVE ACTIVATION`.

APP103 pinned input App commit `76827d3235da748084ac65b6f0b0fe9ee4a6c7e2` and Project input decision `3be178eb019055b97c19e85ad4c6f6e78485fbb9`. This slice changes only tests, synthetic resources, the provenance gate and checkpoint evidence; production Swift, Xcode project, UI defaults and existing user data remain unchanged.

## Actual acceptance

- 653 expanded unit cases / 316 methods, zero failures or skips, on the already selected iPhone 16 Pro simulator, iOS 18.3.1.
- Consumer Release and Xcode project protection pass. Protected project SHA256 remains `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`.
- 25 added cases / 5 methods: original 38-resource provenance; nine original-task recover/receive/reopen scenarios; nine explicit legacy preflight rejections; three identity failures; three raw-result integrity failures.
- Original context/attempt/job/profile/session and manifest/result bytes stay bound. Each successful recovery/reopen case makes six injected GET requests with no body; no POST, multipart, URLSession, live credentials or original-media read.
- Both fresh store/coordinator instances preserve saved result IDs and exact bytes. Partial-copy eligibility and incomplete-perception diagnostic-only states remain distinct. Research staging is not Diary publication.

Actual gate directory: `/private/tmp/DiaryOneJobRecovery-Gate.bZEDoU`. Run entry: `bash scripts/test_job_recovery_simulator.sh 5533BC47-F129-4D4B-9187-8301DF2AEC4D`. Durable evidence beside this file: `APP-ENG-104_unit_summary.json` and `APP-ENG-104_be004_provenance.json`.

Summary SHA256 `e948bb600ee88e68863b7ff90bb54ac05e97bf9aa9984d12e77c0ddc9f2aa60f`; provenance SHA256 `0e10b143411ad9d9ffd7611896f15e27b431fab6f52974f68b1160caba711262`; unit log SHA256 `028cfd744977f4e9de2674de9eabd6f6936f1a1564eb3e8a6895dbf62982a949`.

## Reproduction issue caught before compilation

The original nine context files have no final newline. The first generated multi-file patch omitted a file boundary, merging each following result into a context and leaving nine separate result resources absent. The original-byte gate and independent review rejected this intermediate 29-resource state before build or commit. Only the newly added copies were repaired, retaining original EOF bytes; all 38 original hashes and byte counts then passed. The backend originals, expected manifest hashes, production code and user data were never changed. Keep this failure explanation rather than weakening the hash gate or re-encoding the evidence.

## Limits of this proof and next steps

BE004 envelope objects are a process-local export, not an HTTP capture. The result body is the original result JSON; no same-input Job execution attestation is inferred from an algorithm result without a Job ID. The old four-field preflight remains an expected refusal, not a successful new submission. BE005's separately saved V0.2 shared contract and fixed profile must be implemented in a new checkpoint. Original profile result limits cannot be replaced by a newer preflight.

Actual App reopening still needs durable discovery of the original evidence package: this test intentionally reconstructs the request from the sealed fixture. A later receipt/index must reference the original bytes without rebuilding frames or changing the attempt; missing/corrupt material cannot justify resubmission. UI integration, phone/cloud traffic, real-model quality and complete Beta remain unaccepted.

## Version boundary

Save this slice under a new independent tag `app-be004-original-exchange-20260905`; preserve the prior `app-r2-offline-adapter-20260905`. Final commit/tag and remote readback are recorded in Project APP104 after commit. Use a separate checkout for rollback, not reset/uninstall/data deletion. App private-remote publication and Project publication remain separate facts. APP103 records input principles; this APP104 records tested output and honest exclusions.
