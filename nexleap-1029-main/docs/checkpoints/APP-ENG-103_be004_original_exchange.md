# APP103 — Original BE004 exchange recovery slice

2026-09-05. Input checkpoint; acceptance is recorded separately in APP104.

Baseline: `76827d3235da748084ac65b6f0b0fe9ee4a6c7e2`, branch `codex/app-job-recovery`, prior rollback tag `app-r2-offline-adapter-20260905`. Original Project input decision: `3be178eb019055b97c19e85ad4c6f6e78485fbb9`, under `04_App/integration_checkpoints/APP-ENG-103_be004_original_exchange_input_2026-09-05.md`.

## Purpose and boundaries

Consume the backend's already sealed R2 execution outputs through the real App query, result-admission and persistence APIs. This is the original-job recovery leg of the eventual user-import → phone → cloud → Diary workflow, not a new submission, live endpoint, UI activation, or model-quality acceptance.

All resources are synthetic. No phone, album, desktop test-media, credential, cloud, HTTP listener, model, payment, SDK or Figma action is included. Existing production sources, defaults, Diary data and Your Story must remain unchanged. Eligible/incomplete states remain distinct; no automatic retries or result publication.

## Original-byte provenance

Backend sealed code: `9eb91758e4936702ee580dab8e55fad21329f0bf` (BE004). Exchange manifest SHA256 `630c36b6679317a7eee3c1e50a7cbf299b1edce663e69d0a1edec49bf3e05069`; profile SHA256 `6a31b385ce10eb5eb682039e14d06aea7f98437a9b924389f03ce821a91c23e7`.

The App archives only the 38 JSON resources: manifest, profile, and bundle/context/result/exchange for nine scenarios. Names are flattened with a BE004 prefix; bytes remain unchanged. `scripts/check_be004_fixture_provenance.py` verifies every copied hash, size and inventory from the pinned original manifest without needing the backend directory. The normal job-recovery gate runs it before compiling. This JSON subset check does not claim that omitted JPEGs were bundled or uploaded.

Transport is injected in-process at a deliberately invalid fixture origin. Envelope objects exported by BE004 are serialized only for the test transport shim; they are not original HTTP response bytes. The result response is the original `result.json`, never its file descriptor or a re-encoded object. No original IDs/hashes are rebound and no payload-constructor access control is weakened. A seeded original context represents an already durable dispatch record, not proof that the App performed POST.

## Preserved unresolved contract gap

BE004's four-field preflight limits are expected to be rejected by the current App's seven-field decoder before any media send. That rejection is a required safety characterization, not a joint-submit success. BE005 introduces a separately versioned nine-field contract and shared raw fixtures; its implementation belongs to the next input checkpoint, without rewriting BE004 history or old job bindings.

## Validation and rollback

Run `bash scripts/test_job_recovery_simulator.sh <already-booted-simulator-UUID>` for original-byte provenance, full internal unit tests, Consumer Release and the Xcode project guard. Root coordinates a single build directory. Save failures and final summaries; only then create a new accepted tag and verify private App remote refs.

Rollback by checking out the prior tag in a separate directory. Do not reset the shared worktree, uninstall the App, erase research data, remove dispatch guards or assume code rollback undoes a remote job. Project checkpoint storage and App remote publication are reported separately.
