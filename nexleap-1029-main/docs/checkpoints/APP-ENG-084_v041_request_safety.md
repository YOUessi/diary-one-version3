# APP084 — V04.1 isolated request safety

Input: APP082 `2bbb7eaeae4e6f39e108c3bfa6964d0da44c5e19`, clean before changes; branch `codex/app-v041-request-safety`. Project APP083 records Owner continuation, read-only service observations and scope. Final commit, tag, test counts and remote verification are recorded in Project APP084 rather than embedded recursively here.

## Scope and service facts

The pinned APP078 candidate is still `codex_app_20260904_r1`. Source `x01_server.py` implements synchronous POST `/x02/v0.4.1/preview`, not a job API. There is no supported GET-job, resume, server cancel or idempotency key. `run-sidecar` is another POST execution path, never a recovery GET. Stopping an HTTP wait or receiving a timeout does not prove model work stopped.

This stage adds separate request plumbing; no App composition root, UI, background task or legacy client calls it. The known Mac loopback health endpoint was unreachable in both sandboxed and approved checks. The handoff describes an offline NOT_DEPLOYED candidate. These observations do not establish absence of other cloud resources. No server was started, changed or POSTed.

## Wire and identity rules

- Explicit HTTPS root URL only; no embedded user/password, query, fragment or arbitrary path. Nonempty bounded header-safe bearer remains in memory, never in the journal or App settings. No default destination/credential is shipped.
- GET `/health` must return JSON 200 within 64 KiB and match the pinned V04.1/V03, semantic subcontracts, model readiness, research-only flags and batching rules. Provider/model are bound again to the admitted result trace. Health has no source/build/commit identity: an out-of-band deployment receipt is still mandatory before live activation. Health compatibility is neither upload permission nor a cost guarantee.
- APP082 rechecks explicit selection/current library and returns exact verified bytes. Multipart uses `manifest` / `bundle.json`, then frame_id field names and generated frame filenames. No directory re-open/zip, original file bytes, capture dates, GPS or original names are introduced. Boundary/field injection and body budget failures stop before dispatch. Default multipart cap is 66 MiB including headers, separate from the 64 MiB package default.
- URLSession uses an ephemeral session, no cookie/cache/credential store, bounded streamed response collection (12 MiB for result), no redirect even within the same origin, and no HTTP authentication retry/certificate bypass. There is no App retry loop. HTTPS/TLS/device connectivity and OS-internal transport behavior are NOT certified by injected tests.

## Local dispatch state, cancellation and persistence

The dedicated `X02ResearchDispatchV1` journal creates a record with exclusive-create semantics BEFORE starting POST. File write is flushed before dispatch; partial/unreadable claim files remain blocked. Competing App clients/store instances cannot both claim the same manifest. It stores only candidate/session/manifest hash, validated endpoint, local state and optional status/result ID—not token, image bytes or user text.

| Event | Stored fact | Automatic POST retry |
| --- | --- | --- |
| Cancel/preflight failure before claim | No claimed request | None |
| Claim written; transport cancelled, timed out or disconnected | `outcomeUnconfirmed` | Prohibited |
| Process reopens with that claim | Same unconfirmed state | Prohibited |
| HTTP error or inadmissible response | `responseRejected`, HTTP status | Prohibited; error does not prove no model cost |
| Valid response but a local save step fails | Conservatively unconfirmed | Prohibited |
| Admitted result durably saved, then journal finish succeeds | `admitted`, linked attempt ID | Prohibited |

Cancellation after claim but before the socket starts is intentionally conservative: the record can remain unconfirmed even if nothing was sent. If a complete response arrives at cancellation time, validated local saving may finish; cancellation is not a request to erase an already-returned result. If result saving succeeds but dispatch-record completion fails, the error is `localPersistenceUnconfirmed`, not the false assertion that nothing was saved. Local result reconciliation is a remaining integration gate.

This is an App same-manifest guard, NOT server exactly-once processing. A rebuilt package has a new session/manifest; future UI must retain one package per explicitly authorized attempt and must not bypass an uncertain request by automatically rebuilding it. Different packages/devices, OS-internal behavior and power-loss durability are outside this guarantee. No journal clear/reset/retry/delete API is provided.

Existing raw imports, old V02/V03 clients, Diary archive and Your Story schemas are untouched. Accepted research results remain in APP080's append-only separate store, not promoted into a real day. `EMPTY_DAY` requires an admitted real response; HTTP failure is never converted to an empty day.

## Test evidence and limits

Tests use only locally generated geometric JPEGs and injected HTTP responses. The copied health fixture is explicitly `HANDLER_EXECUTED_IN_MEMORY_NO_SOCKET_NOT_LIVE_HEALTH`. The successful client test rebinds the handed-off empty fixture to generated test IDs/session/hash; that is constructed data, not a model execution or model-quality result. Covered cases include endpoint/token constraints, exact/mutated health, HTTP status/type/size, multipart bytes/limits/header safety, success/reopen, timeouts/cancellation/disconnect, parallel clients, preflight/persistence failure, model drift and corrupt claims. The redirect delegate is invoked on a never-resumed task; this is a policy test, not a live TLS test.

First compilation exposed one missing `try` in the client result guard. The second exposed two in test-response construction. Both were corrected; no contract or validation gate was weakened. Failure diagnostics and final pass summaries are retained in Project APP084. No new UI change means this stage does not claim a fresh full UI regression or a new phone installation; those remain the previous APP082/APP051 evidence as applicable.

Remaining before phone use: verified deployment identity and secure endpoint, current upload/cost consent, explicit controller lifetime/selection revocation, re-opening trusted packages and discovering/reconciling pending records, Figma-defined research vs real-day presentation, force-kill/disk-full/device performance tests, actual HTTPS protocol run, and full end-to-end acceptance. This implementation does not pretend the missing server task-recovery/cancellation APIs exist.

## Rollback

Keep APP082's immutable tag and the new accepted tag. Return code to APP082 without uninstalling the App or clearing user/research data. No Xcode project edit, Figma mutation, algorithm-workspace change, hardware operation, real media read/upload, model request or cloud deployment is part of this stage. The APP078 source-tar off-machine backup gap remains separate.
