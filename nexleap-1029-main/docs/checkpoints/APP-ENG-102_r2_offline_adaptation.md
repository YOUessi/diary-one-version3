# APP102 — R2 / V1.63 offline adaptation

Input: APP101 approved overnight scope, APP100 sealed algorithm handoff, App `c5e3055a0c5325af3a1f78f4e420878b05968ac0`. OFFLINE APP GATE PASS: 628 expanded cases / 311 test methods, zero failures/skips, Consumer Release build and Xcode project guard passed. The separate Project acceptance receipt records this commit and remote/tag verification. No UI/default activation, live endpoint, real media, model call or device install is authorized by this file.

## Why and boundaries

R2 retains the V04.1 result version string while changing the image preparation and runtime policies. A version-string-only switch would misidentify results and could send cropped images advertised as full frame. Use explicit revision identity through request, byte validation, result admission and append-only storage; retain historical R1 defaults and exact schema/fixture bytes.

The existing Xcode synchronized directories include additions without regenerating `project.pbxproj`. Preserve the project guard hash and all existing app/private-data formats. R2 preparation writes a new `ResearchEvidenceV04` directory; R2 result staging writes `X02ResearchAttemptsR2V1`. R1 roots remain unchanged. Shared dispatch guards retain the actual candidate and continue to block repeat submission across readers; an older reader encountering an unknown R2 guard fails closed, never deletes it to retry.

## Required invariants

- R2 explicitly uses sealed input SHA `217eae77733df52bf50505525a70a9e0cf754f69c59d68055afb471a81d99726`, result SHA `10f8c36cc0548873cc7a1c88cd8216da167fbb6f05ac9bd83768f61729679b13`, and source tar SHA `f27855e67c4aca3b010c012a66ea0bf1ec2b4c6018d1b8800c6d26245b9bc138`.
- Actual orientation-corrected complete pixels fit proportionally into a black 768×1024 canvas; both global/per-frame transform fields match. Existing photo/video timing and selection source checks remain. Metadata never relabels cropped R1 bytes as letterboxed R2.
- Requests retain revision; adapter/store mismatches fail before preflight, claim or result fetch. Result trace uses exact expected bundle version and all five exact R2 policies. R1 rejects the new policy receipt, preventing R2 legacy-V03-compatible output from being archived as R1 merely because its schema matches.
- Both source tar and result schema are bound at Job composition. Original Job authorization/profile remains immutable. The R1 synchronous sender and health parser cannot become an unintended R2 route.
- Eligible partial delivery means the algorithm's complete-input, individually validated visible memories. Incomplete perception remains diagnostic, even if arrays contain text. Never truncate soft-length copy, fabricate dates, promote diagnostics or equate formatting verification with real-model quality.
- Result storage stays staging only. Existing conditional publish pointer, cancellation, quarantine and no-second-POST rules remain. No automatic Diary/Your Story migration or replacement happens here.

## Evidence classifications

1. Exact sealed R2 bundle/result bytes test decoding and reference/policy gates.
2. App-rendered synthetic media with correspondingly rebound synthetic responses test App byte preparation and Job coordination under `app102_r2_rebound_inprocess_fixture_v1`. This is an in-process test double, not execution of the algorithm or the BE004 profile.
3. BE004 `be004_r2_v163_fixture_v1` admits only exact archived synthetic inputs. Its separate backend execution receipt and exact result bytes must be verified before claiming joint acceptance; do not feed rebound App fixtures into that profile and call it the same test.
4. An independent sealed runner check is algorithm offline evidence only. No classification implies actual HTTP/TLS, model quality, physical-device persistence or production acceptance.

Gate: `bash scripts/test_job_recovery_simulator.sh 5533BC47-F129-4D4B-9187-8301DF2AEC4D`, after agents release all source files; root coordinates one build directory at a time. New renderer tests inspect synthetic pixel edges, black bars and orientation rather than trusting manifest text. Keep initial failures and final accepted run distinctly in the Project receipt.

Actual accepted run: `/private/tmp/DiaryOneJobRecovery-Gate.dYPawS`; exact test summary is `APP-ENG-102_unit_summary.json` beside this note. The first run U8Iljh failed to compile a test macro's throwing right-hand expression, fixed with a local intermediate. The second run RVq4yf passed 619 cases and failed eight new orientation checks: the synthetic source painter mislabeled Quartz bottom as image top. Only the test painter was corrected; the independent EXIF expected table stayed unchanged, and a raw-JPEG source-only pixel check was added. The third full run passed all 628. No production orientation code was altered to make tests pass. Video coverage proves transformed dimensions, bars and sampling, not asymmetric video rotation-direction or real-video quality.

Independent isolated sealed algorithm runner: 10 positive, 7 result-negative, 9 input-negative checks passed with zero real-model calls. `/private/tmp/DiaryOneR2-Algorithm.pOCrRu/output/codex_offline_evidence.json` SHA256 `3375d5bf3a35ae8d1f9df1a297a0cd45bf8412b60a26509fe08e09af5ce83614`. Clean environment, Python3.12 `-I -B` and a fresh isolated cache prefix prevent inherited credentials/cached source; the main entry installs socket connect/bind prohibition. Source identities remained unchanged. This is not a network service test.

## Rollback

Before accepting APP102, the fallback remains `app-job-recovery-offline-20260904`. After successful gate, create a new non-overwriting annotated tag and independently verify private App remote branch/tag. Return to the prior code in a separate checkout if needed; do not reset the shared working tree or uninstall the App. Preserve all R2 packages, results and dispatch guards for later compatible reopening; older R1 code does not open or migrate them. No user data was backed up or erased by this implementation, and code rollback cannot reverse a server side effect.

Next bounded slices: exact BE004 joint fixture admission/recovery, persistently discoverable request packages and known phone date provenance, approved Figma state/entry wiring. These are not completed by this candidate note.
