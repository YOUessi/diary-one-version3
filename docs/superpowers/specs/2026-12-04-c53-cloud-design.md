# C53 cloud integration

The user selected c53 (freeze the first draft, reselect gallery) and explicitly chose no phone reinstall, with Flash selecting at most 10 images per chapter in call two.

## Approach

Use the existing Direct VLM public contract supported by App build 111518. Add an internal `c53_max10` strategy: c50's original light prompt and all uploaded JPEGs produce the draft; c53's original gallery prompt plus the agreed maximum of 10 and frozen chapter ranges/title/story follow the same JPEGs in a second request. Preserve the c50/c53 request parameters and prompt-last placement. Return original draft text and second-call image decisions through deterministic frame/asset/Live bindings. Record the strategy separately from the compatible wire-contract version.

Alternatives considered: original unrestricted c53 requires a mobile update (some existing outputs contain 11–17 images per chapter); single-call c50 was not the user's chosen method. No manual image truncation, text rewriting, fallback to V08, extra language-repair call, or automatic paid retry is permitted in c53.

## Scope and acceptance

- Qwen3.8-Flash only. Two actual provider requests for a successful generation; failures retain truthful receipts and stop.
- Both calls receive the existing frames unchanged, in input order; no new extraction, masking, OCR filtering or semantic resampling.
- Draft title/story/range remain unchanged. The gallery must refer to its frozen range, have one included cover and at most 10 unique images.
- Keep the App's schema/policy/revision, 250-image capacity and existing media lineage. Reuse existing media bindings for local video/Live display.
- Existing V08 diary records remain readable. Drain queued/running work before switching generation mode; no mutation of old results or account ownership.
- Deploy algorithm code and coordinated BFF/worker mode configuration. Align worker dispatch with the algorithm's one execution slot to avoid the observed busy-429 failure; this is serialized job execution, not two concurrent tasks.
- Run contract/HTTP-count/failure tests, real Flash smoke generation and existing Swift decoding tests. Distinguish these from a fresh on-device upload acceptance test.
- Keep the previous deployment available for rollback. Do not reinstall the phone, change user media or rewrite existing diaries.

The deployment is authorized by the user's request to change the cloud and their explicit selection of the no-reinstall c53 variant. The exact branch, test evidence and deployment status are recorded separately; this document is not a claim of completion.
