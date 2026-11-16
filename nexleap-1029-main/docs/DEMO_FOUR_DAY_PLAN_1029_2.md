# Four-day POV demo plan

Status: editorial plan and native multi-day support; four new media packs are **not completed**. Existing approved material remains intact. This is demo staging, not a production rule, inferred GPS record, real activity count or algorithm output.

## Editorial sequence

| Demo date | Morning / daytime | Later | Reason for grouping |
| --- | --- | --- | --- |
| Aug 16 | Hiking - Woodland trail | Cycling - Tree-lined road | An outdoor day moving from a slower walk to an open road. Keep current hiking/cycling storage identities. |
| Aug 15 | Skateboarding - Riverside promenade | Citywalk - Old town | A city day with contrasting movement and a slower look at busy streets. |
| Aug 14 | Gardening - Backyard garden | Football - Community pitch | Small care at home, then shared energy outdoors. |
| Aug 13 | Offshore boat fishing | Same Chapter continues through the fight and catch | A focused outing warrants its own day; do not invent a second Chapter just to fill the layout. |

2026-10-30 clarification: the user prefers professional fishing from a boat at sea. This supersedes the earlier coastal-rocks location proposal. Use the angler's wearable first-person view, with rod/reel operation, fighting the fish and the catch. Shore hand-catching, diving for lobsters, spearfishing, freshwater fishing, spectator cameras and drone shots do not satisfy this Chapter's source brief. This is an editorial source requirement for the demo, not a restriction on the real product's supported activities.

Times and generic place descriptions will be explicitly stored as `demoPresentation`, never in capture-time, EXIF, GPS or real-location fields. English and Chinese must carry the same meaning. Current sample times/places are visible beneath the timeline time. No exact address is fabricated.

## New Chapter media recipe

Each demo Chapter keeps the previously requested fixture of two silent Live clips, two photos and one real ten-second video, plus an independent two-second Hero. This count is a demo recipe only; UI rendering has no production limit.

- Sea fishing: boat and open water ahead, the wearer's rod loading during the fight, fish near the boat, a wearer-view catch close-up, and an uninterrupted ten-second retrieve/fight. Do not substitute third-person trophy shots or drone footage. Proposed title: **The pull at the end of the line**. Text should follow visible events without claiming fish species, weight or location that has not been verified.
- Gardening: the user's approved source is `https://www.youtube.com/watch?v=MAIZfB-wctU&t=733s`. Natural own-hand herb picking and looking down at plants are valid for this activity. Include the bed, tending, a hand reaching through leaves, the gathered herbs, and a continuous care/harvest action. Proposed title: **A handful of summer**.
- Skateboarding: head/upper-body view of the route and surroundings, approaching a bend/ramp, rolling through it, and nearby public space. Avoid an entire sequence framed at the shoes or deck. Proposed title: **A little momentum**.
- Football: field/teammates ahead, receiving a pass, looking up to pass, moving into space, and a short continuous play. Avoid a sideline spectator, goal-mounted camera, or ten seconds of feet alone. Proposed title: **One more pass**.

For every cut retain source URL/creator, source in/out, recording method, native dimensions, portrait crop rectangle, resulting dimensions/duration, audio state, hashes and contact sheet. Deliver at least 720 x 1280 without upscaling a smaller native crop. Check the entire short segment, not only one thumbnail. Do not label generated still-motion as a real captured video.

## Source acquisition checkpoint

- 2026-10-29: attaching the existing garden browser tab timed out. The subsequent native Chrome computer-control call was explicitly stopped with: **Computer Use is not allowed on the current browser URL**. No alternate screen-control or recording path was used to circumvent it.
- Direct ordinary requests to two new Pexels skate candidates and one Vecteezy fighting-fish candidate returned HTTP 403. No retries with spoofed sessions, cookies, proxies or access-control bypasses were attempted. The fishing candidate was freshwater and is not a completed sea-fishing substitute.
- Existing garden and sea-fishing records are visual references, not locally playable source files. A screenshot/thumbnail is not a completed video pack.
- Browser recording or accessible local source clips are still needed to finish the four new packs. No purchase was made.
- 2026-10-30 update: ordinary public-file downloading has now been verified, including a complete 4K boat-fishing file with a matching published checksum. This supersedes the earlier acquisition-only impasse; it does not mean the footage passes the wearable-POV requirement. Both inspected BlacktipH candidates contain predominantly third-person shots. Neither is activated in the app. See `MEDIA_SOURCE_RESEARCH_20261030.md` for the downloader test and source-acceptance distinction.

## Integration rules before activating the four days

1. All referenced files must exist and pass full-cut visual/technical checks before a new Chapter appears in the app.
2. Move Citywalk to Aug 15 only with a tested migration preserving its existing demo notes/feedback; keep the old storage files for rollback. Real imported archives remain untouched.
3. Each day may reference only its own prebuilt Recap. Never reuse the existing three-activity Recap for a different subset/day. A missing Recap stays absent; frontend does not decide real generation eligibility.
4. Check calendar coverage, descending day pagination, within-day time order, scrolling header dates, search result links, bookmarks, notes, and return position across four days.
5. Do not mark this plan complete, publish placeholder Chapters as finished, or claim the current three-Chapter pack is already a four-day demonstration.
