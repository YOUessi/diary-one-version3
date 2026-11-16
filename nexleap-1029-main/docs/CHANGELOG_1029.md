# Nexleap-1029 frontend change record

Baseline: `9d0e000` (APP121 / 1023.41). Design: Figma `wAN41az3LOhcp2Jb1peZqv`, with UI-DEV-057 standards and UI-DEV-061 media. This branch preserves source history; it does not modify the original App checkout.

## 063B · Copy correction

User clarified that the homepage needs about half the original paragraph, not a five-word slogan. Six English teasers now have 16–22 words; Chinese versions have 27–36 characters. Detail narratives, source media, Live lifecycle and storage identities are unchanged. Figma, native bundle and Web share these descriptions; counts are fixture checks, not product text caps.

## 063 · 2026-10-30 update

Added three mandatory POV demo Chapters, staged four days, shared assets in Web/iOS/Figma. Home covers now loop silently using the existing two-second Hero; home-only bilingual teasers shortened. Full detail narrative and existing user data remain. See [063 handoff](DEMO_MEDIA063_HANDOFF.md) for evidence, files, source provenance, interface addendum and rollback. This supersedes the static-home and three-chapter inventory below, retained as history.

## Original product-facing changes

1. Life uses the approved single chronological column, fixed date and miniature calendar. No home logo/search/repeated day heading, Aha cards, or home Starred filter. Chapter cover stays static; the UI consumes service order without limiting output counts.
2. Calendar opens over its original context. Known empty, unknown, future and populated dates remain distinct. Selection failures retain readable content; stale responses cannot replace newer choices.
3. Chapter uses an edge-to-edge silent Hero, 3:4 body media, inline silent Live loops, static photos and explicit video playback. One visible Live and one audible player are coordinated; background, offscreen and share transitions suspend playback.
4. Captured-by-me gallery and eligible Daily Recap use source-position media overlays. Share and Save are separate; saving uses the system Photos result. Photos have no video progress controls. Recap audio preview/export follows the same toggle.
5. My lifestyle becomes an evidence-backed atlas, not tag clustering in the client. The bundled illustrative atlases are explicitly examples; their sample totals are not derived from the three sample chapters.
6. Device keeps compact device/cloud storage, Automatic capture, Left Dial and bottom firmware. No redundant settings icon/page. Four dial slots and the 2/5-minute option are frontend drafts until a real device acknowledges a command.
7. Account preserves the original profile hierarchy and follows the approved setting order. Interests are selected first; unmatched searches reveal custom entry. Paid plan choices show confirmed prices but do not change real entitlements without verified receipts.
8. Local profile/avatar editing, language, appearance, photo watermark preference, privacy, notification choices, Help, first-use guide and demo identity/logout remain connected to explicit local/demo state.
9. Launch is 2.5 seconds including fade, with black background and white brand. Launch blocking is implemented on the splash layer itself, rather than disabling the initial control tree.
10. Typography, icon scales, decorative hit testing, material backdrops and compact action sheets use shared tokens. Dynamic Type may reflow content rather than shrink text to force the original canvas.

## Demo inputs and privacy

- Three approved forward-facing POV chapters: hiking, cycling, citywalk. Each sample has 2 Live clips, 2 photos, 1 manual video, plus a Hero. This is demonstration composition, not product cardinality.
- The 30-second Recap is a prebuilt illustrative montage, not an algorithm output. Garden/sea-fishing are not represented by fake completed clips.
- Legacy private Folder 1 footage is not published or bundled in this new repository.
- No background album scan or automatic upload is introduced. Local import retains available time/location provenance; missing metadata is explicit.
- Demo edits/stars/feedback remain in separate local namespaces. Updating the app preserves existing real data; logout does not erase it.

## Engineering handoff

See `BACKEND_ALGORITHM_HANDOFF_1029.md`, `API_CONTRACT_1029.json` and `DESIGN_TRACEABILITY_1029.md`. Hardware, account verification, cloud processing, paid entitlements, OTA and algorithm quality are separate integration gates. The frontend does not manufacture successful receipts, output thresholds, lifestyle findings or rerun a completed day.

## Acceptance and rollback

Final evidence, exact build identity, repository commit and phone receipt belong in `ACCEPTANCE_1029.md`. Intermediate compilation or mock UI screenshots do not prove real-service readiness. The initial source remains reachable; preference schema rollback requires the documented v1 backup restoration after preserving current v2 data. Never uninstall to replace an installed build.
