# APP-ENG-116 — Nexleap 1023 frontend input

Date: 2026-10-23. Status: implementation started; no release claim.

## Authority and rollback baseline

- Formal app: `/Users/gordonhsing/Projects/Nexleap/Diary-One-iOS`.
- Clean input commit: `2c8561bab549723c877565288b0da610c4d820ef`.
- Figma: `Nexleap-1.1-1023`, file `vPm5LsOkWxCNpeV93Qzyex`.
- Design input: `04_App/design_handoffs/UI-DEV-036_2026-10-23/DEVELOPMENT_HANDOFF.md` in the planning repository; preserve this frozen package.
- Live read session: `ac6c142e-b5a1-4732-8d96-460c7c2b20e5`; initial nodes Diary `2541:14928`, Device `2541:15600`, Account `2541:15666`.
- Preserve existing archives, raw assets, profile, notes, backend gates and Xcode project structure. No data migration or deletion is authorized by a visual update. Do not push GitHub during this version's development.

## Owner addition

Place a low-emphasis `导入素材（测试）` action at the very bottom of Device content. Offer Photos and local Files. Only explicit selections may enter the local test library; no enumeration of the whole photo library, no upload or generation on selection. The importer remains internal-build-only. Consumer builds must not gain the internal importer or cloud test tools.

Owner additionally requires selected media's capture time and geographic metadata to survive import for later chronology/clustering, while backend and algorithm remain disconnected. Retain available original metadata with provenance; mark missing/unzoned values honestly. Local storage may function independently; do not claim generation/upload. See `APP116_material_import_contract.md` for the transport-free handoff draft, unknown policy and rollback boundary.

## Delivery slices

1. Semantic visual foundation, Device + settings, local selection/import and tests.
2. Diary reading/calendar/editorial layout; Chapter and Aha presentation/playback.
3. Memory priority, Account/local settings, bilingual and appearance completion.
4. Independent native visual/interaction regression and backend/algorithm handoff.

Every slice records actual completion and missing evidence. This document does not mark all slices complete. Design examples are not real connection, sync, account, upload or generation success.

### First checkpoint — 2026-10-23

Device/import, local Account/display settings and the fixed Diary header/calendar are now implemented and simulator-tested. Editorial Chapter/Aha/Memory migration remains incomplete. See [the actual acceptance receipt](APP116_acceptance_2026-10-23.md); the initial scope above is not rewritten as if all slices shipped together.

## Integration boundary

Frontend/algorithm remain decoupled. UI rules become versioned acceptance requirements, not silent modifications to the current backend wire contract. Backend and algorithm must acknowledge explicit output capability, identity, duration/provenance, chronology, finalization, retry, and media custody contracts before live integration. Existing X02/R2 acceptance gates are retained. Clustering, selection weights and implementation internals remain algorithm-owned.
