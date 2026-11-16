# APP117 — Device status, Life and personal-content naming

Date: 2026-10-23. Baseline: native `6d3276d80f50bafd49f9d31991d09f721333b5bd`; design `Nexleap-1.1-1023`, followed by owner-directed UI-DEV-037 changes. This is a scoped UI/contract revision, not proof of hardware or algorithm integration.

## Confirmed owner decisions

- The home destination is **Life** in English and Chinese. Persisted `ProductTab.diary`, raw value `Diary`, `tab.diary` and existing archive/API identifiers remain unchanged.
- Bottom navigation keeps its existing structure, hit areas and Account glyph. Life, Memory and Device use recognizable `house`, `photo.on.rectangle`, and `headphones` symbols.
- Device connection and battery form one compact centered row under the product rendering and immediately above the model name. Product name is not concatenated with battery percentage.
- Connection is communicated by icon **and** label, not color alone. Connected is green, connecting amber, disconnected red with a broken-link vector. Battery has a battery icon and percentage; absent or stale information is `—`, never zero or a retained previous percentage.
- Device mock/demo controls must never be production telemetry. Production cannot change connection or battery by tapping status.
- Latest owner naming supersedes the earlier `Your lifestyle` choice: **My lifestyle / 我的生活方式**, **Captured by me / 我拍摄的**, **My story / 我的补记**. Instructional sentences addressing the user are not blindly rewritten into first person.
- Privacy, Notifications and Language use native inline navigation titles already. Help & Feedback has been aligned with that same one-row navigation treatment. System back-swipe and safe-area behavior are retained.

## Device state ownership and rendering

| State | Icon / text | Battery | Behavior in actual App |
|---|---|---|---|
| Disconnected | Broken chain + Not connected | Empty battery outline + `—` | Read-only status; Connect opens current integration information |
| Connecting | Reconnection symbol + Connecting | `—` | Reserved presentation; not emitted by current gateway |
| Connected | Chain + Connected | Valid 0–100 percent and battery icon | Reserved presentation; not emitted by current gateway |
| Charging | Connected remains unchanged | Bolt battery + percent | Requires an actual valid battery reading in future telemetry |
| Low battery | Connected remains unchanged | Amber battery icon + percent | Preview uses 15%; display warning boundary is 20%, not a power-management policy |

Status transition is 180 ms ease-in-out; Reduce Motion removes animation. Touch regions in the demo are 44 pt high. Colors use the existing semantic light/dark tokens: success `#455B3E/#B3CEAA`, danger `#AD3B30/#FF8B82`, warning `#84542E/#E4BF92`. The broken-chain vector is shared with UI-DEV-037; nonexistent SF Symbol `link.slash` is not used.

The live gateway currently exposes only `.disconnected`. It remains the authority; a switch over that enum forces future integration to consciously map new states. Frontend preview does not alter `DeviceStatusVM`, permissions, Bluetooth, Wi-Fi, cloud upload, firmware, or algorithm state.

## Explicit DEBUG preview boundary

`APP117DevicePreviewHost` is compiled only under `#if DEBUG`, in the internal target. It activates only with a valid UUID in the `APP117_DEVICE_PREVIEW_SESSION` launch environment. Normal Debug launch and every Release launch bypass it.

- Tapping connection cycles **connected → disconnected → connecting → connected**. Connecting is a manually advanced visual fixture, not an actual connection attempt or timed timeout policy.
- While connected, tapping battery cycles **82% → 15% → charging 54% → 82%**. Disconnected/connecting hides the reading and disables battery cycling.
- The new-recordings card has 12 fixture recordings. Its preview Sync sets the in-memory fixture count to zero. It does **not** transfer media, create an import, publish memories, upload, or call an algorithm.
- Controller state is memory-only and resets on launch. AppStorage uses a UUID-specific `APP117Preview-*` suite; archive/profile/display settings are also isolated from normal user data.
- `APP117_PREVIEW_LANGUAGE=zh-Hans` and `APP117_PREVIEW_APPEARANCE=dark` support deterministic QA. They have no effect outside the explicit preview host.
- There is no “sample device” banner inside the designed screen. QA entry and evidence labeling communicate the preview context instead. This must not be presented as evidence that real hardware connected.

Integration gate: remove/omit the fixture host from production, keep status read-only, use hardware acknowledgments for capture preferences and sync lifecycle, and never infer successful pairing from a locally clicked icon. New backend/algorithm developers must read this boundary before using the preview as an implementation reference.

## Lifestyle handoff — intentionally decoupled

`LifestyleSeriesVM` is an optional presentation contract, not a frozen transport schema or clustering implementation. It contains stable series ID, presentation title, summary, and traceable evidence `{memoryID, dayID, title}`. `MemoryRepository.lifestyleSeries` defaults to an empty array. Existing `TopicVM` tags are **not** converted or relabeled as lifestyle series.

- The feature's value is recognizing recurring interests and ways of living across days: fishing, running, city walks, diverse food exploration. A tag, a single meal or a single outing is not by itself proof of a personal habit.
- The algorithm team owns eligibility, evidence sufficiency, confidence, temporal window, title/summary generation, ordering, updates and removal. None of those thresholds is frozen here.
- The frontend displays only explicitly supplied series with nonempty IDs/title and traceable evidence references. It does not compute recurring behavior, thresholds or similarity. Minimum day counts are **not** imposed as a substitute for an algorithm contract.
- Actual data is currently empty and honestly displays an empty state. No fabricated lifestyle is inferred from the user's imports. The primary captured-content section stays above lifestyle.
- Future API review must add explicit displayability/status, locale, pagination, stable memory navigation references, deleted/private evidence handling and result-version identity. The current presentation evidence list is not a substitute for a linked real-memory detail endpoint.
- No hidden upload authorization is created. Photo import, cloud consent and lifestyle inference remain separate boundaries.

## Changed implementation surfaces

Shared: `AppTabBar`, `ProductTab`, localization bundles; Device: `DeviceIdentityPresentation`, `DeviceIdentityStatusRow`, `DeviceDisconnectedView`, DEBUG `DevicePreviewController` and internal preview host. Memory: `LifestyleSeriesVM`, optional repository property, `MemoryHomeView`; personal story titles in detail/editor; Account help inline title and privacy section naming.

No PBX structure changes, no new runtime dependency, no remote push, no iPhone installation. Existing local imports, metadata lineage, archive schema and algorithm pipeline remain unchanged. Native and UI-DEV-037/Figma evidence must be reviewed separately; passing native tests does not prove full Figma coverage or production readiness.
