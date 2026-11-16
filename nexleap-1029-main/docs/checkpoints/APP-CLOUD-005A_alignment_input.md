# APP-CLOUD-005A — Formal App / Cloud 005 alignment input

Date: 2026-09-10. Status: accepted implementation scope; not acceptance evidence.

## Objective and exact inputs

Advance the formal App's next small iPhone end-to-end gate by aligning its existing
internal Job pipeline with accepted Cloud 005. This is a compatibility stage, not
a replacement UI, an algorithm upgrade, or a live deployment.

- iOS: `fbda39b818e8c668447b80b77badac6570931e75`, branch `codex/app-job-recovery`, clean.
- Cloud documentation HEAD: `257205a6aec42f7560a75fc5fc5e8714b6f78eaa`, main, clean.
- Cloud 005 executable source: `56d941fdc9fe58bf9973ff811c87fa6743e27ef7`.
- Cloud archive SHA256: `66032751d79cd292970440cc8852a9178b63621870cb09ba83c0b7baf4e6ed19`.
- Algorithm stays R2/V1.63; source `f27855e67c4aca3b010c012a66ea0bf1ec2b4c6018d1b8800c6d26245b9bc138`.
- Result schema stays `10f8c36cc0548873cc7a1c88cd8216da167fbb6f05ac9bd83768f61729679b13`.
- Protected Xcode project verified: `1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`.

Read APP-ENG-115 implementation checkpoint and Cloud 040/041/042 during the
preceding review. Old higher-level `Nexleap-Diary-One/04_App/integration_checkpoints`
references do not resolve at their archived location. Do not rewrite those accepted
records or shared project status. This independently named series avoids colliding
with historical APP-ENG-116+ references and is authoritative only for this batch.

## Confirmed defect and minimal change

App default profile is `r2_v163_qwen3_vl_flash_20260122_v1`; Cloud 005 accepts only
`r2_v163_qwen3_vl_flash_20260122_prompt_json_v2`. Existing process-local tests build
both identities from the App, so they cannot expose this drift. Keep strict
identity checks; change only the App default for NEW jobs. Never rewrite saved
job identities, retry an old attempt, or erase existing user content.

Freeze authenticated service-info response bytes from the pinned Cloud source,
plus independent non-secret execution identity constants. Verify their provenance,
and consume them in App tests without reconstructing expected fields from App
constants. Exercise valid preflight, old/wrong identity rejection, occupied runtime,
and the existing local preparation / single POST / GET-only recovery boundary.
Use the actual 005 three-asset limits, including rejection above that limit.

## Exclusions, verification, and rollback

- No Figma/UI/text/design change; no hardware/SDK work; no phone installation.
- No Photos access, original media, real credentials, external HTTP or paid model calls.
- Cloud source remains read-only. Fixture export runs in a temporary pinned-source
  archive with synthetic credentials and no listener or executor.
- Run provenance and project guard, focused regression, full App unit suite and
  consumer Release compile. Failed/unrun gates must be reported explicitly.
- Save input before implementation and accepted evidence afterward. Roll back the
  code batch by reverting its commit; preserve journals and archives. The old App
  intentionally remains incompatible with 005 for new submissions; rollback is
  not permission to downgrade cloud state or clear it.
- Deployment, paid synthetic validation, iPhone selected-media validation and
  production readiness remain separate, unfinished gates. Cloud 005 is still a
  single-attempt staging gate, not a daily multi-run service.
