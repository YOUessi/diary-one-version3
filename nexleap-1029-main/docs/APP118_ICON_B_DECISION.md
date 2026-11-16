# APP118 — Tab icon family B accepted

Date: 2026-10-23.
Decision: the user explicitly chose **B · 留白网格** in this turn. This supersedes the earlier “pending choice / do not replace tab icons” status for these three glyphs only.

## Exact scope

| Tab | Accepted visual | Added template assets |
|---|---|---|
| Life | Four rounded outline cells | `D1LifeTabB`, `D1LifeTabBSelected` |
| Memory | Rounded card with the lower stacking outline | `D1MemoryTabB`, `D1MemoryTabBSelected` |
| Device | Two connected chain loops | `D1DeviceTabB`, `D1DeviceTabBSelected` |
| Account | Existing approved glyph | Unchanged `D1AccountGlyph` |

Source authority: `04_App/design_handoffs/UI-DEV-038_2026-10-23/demo/icon-proposals.js`, `sets.spatial`. Each added SVG preserves its exact element positions and path commands. Source canvas is 24 × 24, no fill, round line caps / joins. Resting stroke is 1.65 source units; selected stroke is 1.9. The image assets are vector-preserving templates so existing light/dark text-color tokens continue to supply the tint.

`AppTabBar.swift` changes only the three-glyph renderer. The existing 24 × 22 icon slot, 52 pt minimum item height, caption spacing, capsule, label text, selected state, accessibility labels / identifiers, and tap routing are unchanged. Square B assets fit proportionally inside the existing slot (22 × 22 rendered footprint); they are not stretched to 24 × 22. Account retains its original rendering branch and original asset. Existing legacy assets and `ProductTab.systemSymbol` compatibility metadata are retained; the visible custom tab bar now selects B assets.

## Validation and handoff

- Static checks passed for all six SVGs: XML parsing, exact `spatial` source-path parity, 24 × 24 source viewBox, correct state stroke width, matching manifest filename, vector preservation and template intent. `git diff --check` and the existing project guard also pass; the accepted project checksum is unchanged by B.
- `APP118TabIconBTests` adds three parameterized asset-pair checks (24 × 24 availability, differing selected/resting raster result) plus one existing Account availability check. All passed in the final integration run described below.
- No simulator or DerivedData operation was performed during the initial static icon phase while the settings agent held that lane. After that lane was released, the final B build and UI validation were completed. Earlier import/launch screenshots and package hashes remain historical evidence, superseded for package identity by the final receipt below.
- No project structure / pbx, guard checksum, tab labels, layout, navigation, backend or media changes. No old asset was deleted. No commit, push or physical-device install by this subtask.

## Final integration validation

Final evidence: `docs/checkpoints/evidence/APP-ENG-118/b-accepted/evidence-index.json`.

- 23 unit-test functions / 27 parameterized executions passed across 5 suites, including B, import presentation, compiled launch contract, local notification preferences and diary refresh.
- 10 UI tests passed: import 4, settings 5, B 1. The B test traverses all four tabs in light/dark and verifies selected state. 26 screenshots are retained, including the 8 tab states; the existing Account glyph and tab layout remain unchanged.
- Final Internal Debug, offline Internal Release and consumer Release builds passed. Both Release launch checks and the protected-project guard passed. B did not change the accepted project hash.
- Executable, actual Swift `debug.dylib`, Info and compiled-assets hashes match before and after UI testing. Final Swift dylib: `489b6d128ed234c4d69dc0100886799b0ff33cb65e8e05b778ee68b851aa4fb3`. Package identity and a local simulator ZIP receipt are linked from the evidence index.
- A review found non-actionable import-sheet cards still inviting taps. The final package includes the scoped context-aware copy correction and its English/Chinese unit coverage. The earlier B pass is preserved under `b-final/` as pre-copy-fix; the final pass is `b-accepted/`.
- The initial final-copy unit run could not load its test bundle because an ordinary build removed the test plug-in. The failed receipt is preserved. Rebuilding with `build-for-testing` corrected test packaging; no product workaround was added.
- No physical iPhone installation: the coordinator's read-only check reported GD iPhone unavailable. Simulator fixtures are not real media, backend or production acceptance.

## Reproducible verification order

1. Compile both targets with the same final B resources; run `APP118TabIconBTests` using the Internal test scheme.
2. Inspect Life, Memory and Device selected/unselected states in both appearances, with Account unchanged. Confirm proportional rendering and no clipping in the existing icon slot.
3. Build the UI runner and final Internal package in the same DerivedData. Finish with Internal `build-for-testing` (not ordinary `build`) when unit tests will run, then explicitly install. Verify actual `debug.dylib`, Info and compiled assets before and after tests, not only the executable stub. Earlier APP118 evidence documents the XCTest automatic reinstall pitfall.

## Rollback

Restore the previous `ProductTabGlyph` renderer only if the B choice is explicitly reverted. The six B resources may remain unused until a reviewed cleanup; existing assets were not overwritten and do not require reconstruction. Do not roll back unrelated APP118 import, launch or settings changes, and do not modify the project guard for a resource-only glyph rollback.
