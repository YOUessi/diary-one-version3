import Foundation
import Testing
@testable import DiaryOneInternal

private final class R2ResearchFixtureBundle: NSObject {}

/// All fixtures are exact JSON bytes from the sealed R2 synthetic handoff.
/// These assertions exercise admission, not model quality or a live service.
struct X02R2ResearchTests {
    static let cases = ["visible", "partial_delivery", "all_copy_blocked", "partial_perception_blocked",
                        "all_perception_blocked", "empty", "highlight", "fallback", "soft_length_retained"]
    static let policyNames = ["chapter_selection_response", "aha_pair_conflict", "content_brief",
                              "writer_exit", "subject_granularity"]

    @Test func revisionIdentityIsExplicitAndExistingDefaultIsStillR1() throws {
        let old = try X02V041ResearchAdapter()
        let new = try X02V041ResearchAdapter(revision: .r2)
        #expect(old.revision == .r1)
        #expect(new.revision == .r2)
        #expect(X02V041ResearchAdapter.candidate == old.revision.candidate)
        #expect(X02V041ResearchAdapter.inputSHA256 == old.revision.inputSHA256)
        #expect(X02V041ResearchAdapter.outputSHA256 == old.revision.outputSHA256)
        #expect(new.revision.candidate == "codex_app_20260904_r2")
        #expect(new.revision.inputSHA256 == "217eae77733df52bf50505525a70a9e0cf754f69c59d68055afb471a81d99726")
        #expect(new.revision.outputSHA256 == "10f8c36cc0548873cc7a1c88cd8216da167fbb6f05ac9bd83768f61729679b13")
        #expect(new.revision.sourceSHA256 == "f27855e67c4aca3b010c012a66ea0bf1ec2b4c6018d1b8800c6d26245b9bc138")
        #expect(new.revision.bundleVersion == "DIARY_ONE_APP_LIBRARY_BUNDLE_V04")
        #expect(new.revision.spatialTransform == "ASPECT_FIT_LETTERBOX")
        #expect(old.revision.evidenceDirectoryName != new.revision.evidenceDirectoryName)
        #expect(old.revision.attemptDirectoryName != new.revision.attemptDirectoryName)
        let encoded = try JSONEncoder().encode(ResearchAlgorithmRevision.r2)
        #expect(try JSONDecoder().decode(ResearchAlgorithmRevision.self, from: encoded) == .r2)
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(ResearchAlgorithmRevision.self, from: Data("\"r3\"".utf8))
        }
    }

    @Test(arguments: cases)
    func sealedR2StatesAdmitWithoutBecomingRealDays(_ name: String) throws {
        let (adapter, request, data) = try fixture(name)
        let attempt = try adapter.admit(resultData: data, request: request)
        let expected = ["visible": 2, "partial_delivery": 1, "highlight": 1,
                        "fallback": 1, "soft_length_retained": 1][name] ?? 0
        #expect(attempt.visibleItems.count == expected)
        #expect(attempt.request.revision == .r2)
        #expect(attempt.request.manifestData == request.manifestData)
        #expect(attempt.resultData == data)
        let result = try JSONDecoder().decode(ResearchJSONValue.self, from: data)
        #expect(result["timeline_date"] == .null)
        #expect(result["timeline_basis"] == .string("SYNTHETIC_SEQUENCE_ONLY"))
        #expect(try result.required("trace").text("input_bundle_version") == adapter.revision.bundleVersion)
        #expect(try result.required("trace").text("provider") == "fixture")
        #expect(try result.required("trace").text("model") == "codex-app-handoff-placeholder-only-r2")
        if name == "partial_delivery" {
            #expect(attempt.coverageState == "COMPLETE")
            #expect(attempt.deliveryState == "READY_WITH_ITEM_BLOCKS")
            #expect(attempt.visibleItems.allSatisfy { $0.visibility == "VISIBLE_PREVIEW" })
        }
        if name == "partial_perception_blocked" {
            #expect(attempt.items.count == 2)
            #expect(attempt.coverageState == "PARTIAL_UNRESOLVED")
            #expect(attempt.semanticState == "UNRESOLVED_DAY")
            #expect(attempt.deliveryState == "PIPELINE_BLOCKED")
        }
        if name == "empty" {
            #expect(attempt.semanticState == "EMPTY_DAY")
            #expect(attempt.deliveryState == "NO_GROUNDED_MEMORY")
        }
    }

    @Test func softLengthReceiptRetainsOriginalCopyWithoutTruncation() throws {
        let (adapter, request, data) = try fixture("soft_length_retained")
        let attempt = try adapter.admit(resultData: data, request: request)
        let item = try #require(attempt.visibleItems.first)
        let result = try JSONDecoder().decode(ResearchJSONValue.self, from: data)
        let aha = try #require(result.list("ahas").first)
        let originalStory = try aha.text("story")
        #expect(item.text == originalStory)
        #expect(item.text.unicodeScalars.count > 24)
        #expect(attempt.deliveryState == "READY_PRIMARY_COPY")
    }

    @Test func eachRevisionRejectsOtherRevisionManifestsAndSnapshots() throws {
        let old = try X02V041ResearchAdapter()
        let (new, newRequest, newResult) = try fixture("empty")
        let oldManifest = try resource("X02V041_empty_bundle")
        let oldResult = try resource("X02V041_empty_result")
        let oldRequest = try old.prepareRequest(manifestData: oldManifest, expectedRawAssetIDs: rawIDs(oldManifest))
        #expect(throws: (any Error).self) {
            try old.prepareRequest(manifestData: newRequest.manifestData, expectedRawAssetIDs: newRequest.rawAssetIDs)
        }
        #expect(throws: (any Error).self) {
            try new.prepareRequest(manifestData: oldManifest, expectedRawAssetIDs: oldRequest.rawAssetIDs)
        }
        #expect(throws: (any Error).self) { try old.admit(resultData: newResult, request: newRequest) }
        #expect(throws: (any Error).self) { try new.admit(resultData: oldResult, request: oldRequest) }
        // Valid byte/hash pairs still cannot cross the revision boundary.
        let bytes = Data("offline frame hash identity".utf8)
        for (adapter, other, request) in [(old, new, oldRequest), (new, old, newRequest)] {
            let manifest = try changed(request.manifestData, ["assets", "0", "frames", "0", "sha256"], PinnedResearchSchema.digest(bytes))
            let prepared = try adapter.prepareRequest(manifestData: manifest, expectedRawAssetIDs: request.rawAssetIDs)
            let value = try JSONDecoder().decode(ResearchJSONValue.self, from: manifest)
            let asset = try #require(value.list("assets").first)
            let frame = try #require(asset.list("frames").first)
            let frameID = try frame.text("frame_id")
            try adapter.verifyFrameBytes(bytes, frameID: frameID, request: prepared)
            #expect(throws: (any Error).self) { try other.verifyFrameBytes(bytes, frameID: frameID, request: prepared) }
        }
    }

    @Test func actualR2LegacyV03ReceiptCannotBeRelabeledAsR1() throws {
        let old = try X02V041ResearchAdapter()
        let manifest = try resource("R2_legacy_v03_bundle")
        let result = try resource("R2_legacy_v03_result")
        let request = try old.prepareRequest(manifestData: manifest, expectedRawAssetIDs: rawIDs(manifest))
        let value = try JSONDecoder().decode(ResearchJSONValue.self, from: result)
        #expect(try value.required("trace").text("input_bundle_version") == old.revision.bundleVersion)
        // The old schema and top-level result string genuinely pass. Policy
        // identity supplies the missing revision guard in the adapter.
        let schema = try PinnedResearchSchema.bundled(old.revision.outputSchemaResourceName, sha256: old.revision.outputSHA256)
        try schema.validate(value)
        #expect(throws: (any Error).self) { try old.admit(resultData: result, request: request) }

        let oldManifest = try resource("X02V041_empty_bundle")
        let oldRequest = try old.prepareRequest(manifestData: oldManifest, expectedRawAssetIDs: rawIDs(oldManifest))
        let oldResult = try resource("X02V041_empty_result")
        _ = try old.admit(resultData: oldResult, request: oldRequest)
        let contaminated = try changed(oldResult, ["decision_trace", "runtime_policies"], ResearchAlgorithmRevision.r2.requiredRuntimePolicies!)
        #expect(throws: (any Error).self) { try old.admit(resultData: contaminated, request: oldRequest) }
    }

    @Test(arguments: policyNames)
    func everyPinnedR2PolicyIsRequiredAndExact(_ key: String) throws {
        let (adapter, request, data) = try fixture("visible")
        let missing = try changed(data, ["decision_trace", "runtime_policies", key], nil)
        let wrong = try changed(data, ["decision_trace", "runtime_policies", key], "UNPINNED_POLICY")
        #expect(throws: (any Error).self) { try adapter.admit(resultData: missing, request: request) }
        #expect(throws: (any Error).self) { try adapter.admit(resultData: wrong, request: request) }
    }

    @Test func absentNullEmptyOrAdditionalPolicySetIsNotR2() throws {
        let (adapter, request, data) = try fixture("visible")
        let invalidSets: [Any?] = [nil, NSNull(), [String: String](), ["unknown": "policy"], "not-an-object"]
        for value in invalidSets {
            let changedData = try changed(data, ["decision_trace", "runtime_policies"], value)
            #expect(throws: (any Error).self) { try adapter.admit(resultData: changedData, request: request) }
        }
        let extra = try changed(data, ["decision_trace", "runtime_policies", "structure_acceptance"], "DIARY_ONE_X02_STRUCTURE_ACCEPTANCE_V01")
        #expect(throws: (any Error).self) { try adapter.admit(resultData: extra, request: request) }
    }

    @Test(arguments: Array(0..<25))
    func resultIdentityReferenceAndStateMutationsAreRejected(_ index: Int) throws {
        let (adapter, request, original) = try fixture("visible")
        let dictionary = try json(original)
        let observations = dictionary["observations"] as! [[String: Any]]
        let foreignFrame = (observations.last!["evidence_frame_ids"] as! [String])[0]
        let mutations: [([String], Any)] = [
            (["schema_version"], "DIARY_ONE_X02_STAGED_PREVIEW_V03"),
            (["storyline_contract_version"], "DIARY_ONE_X02_STORYLINE_V02"),
            (["timeline_date"], "2026-09-05"),
            (["time_reliability", "capture_time_reliable"], true),
            (["session_id"], UUID().uuidString),
            (["bundle_manifest_sha256"], String(repeating: "0", count: 64)),
            (["chapters", "0", "hero_asset_id"], UUID().uuidString),
            (["chapters", "0", "selected_media", "0", "evidence_frame_ids"], ["not-uploaded"]),
            (["chapters", "0", "selected_media", "0", "evidence_frame_ids"], [foreignFrame]),
            (["chapters", "0", "selected_media", "0", "source_asset_id"], observations.last!["source_asset_id"]!),
            (["observations", "1", "id"], observations[0]["id"]!),
            (["observations", "1", "source_asset_id"], observations[0]["source_asset_id"]!),
            (["chapters", "0", "claims", "0", "text"], "Forged fact"),
            (["chapters", "0", "publication_status"], "STAGED_PREVIEW_DIAGNOSTIC_ONLY"),
            (["trace", "asset_count"], true),
            (["trace", "input_bundle_version"], "DIARY_ONE_APP_LIBRARY_BUNDLE_V03"),
            (["selected_memory_outcomes", "0", "media_state"], "S10_MEDIA_BLOCKED"),
            (["selected_memory_outcomes", "0", "memory_id"], UUID().uuidString),
            (["decision_trace", "perception_batching", "unresolved_asset_ids"], ["foreign"]),
            (["chapters", "0", "selected_media", "0", "role"], "SUPPORT"),
            (["decision_trace", "evidence_selection", "selected", "0", "canonical_offset_ms"], 1500),
            (["decision_trace", "evidence_selection", "selected", "0", "selection_order"], 1),
            (["moments", "0", "source_asset_ids"], [observations.last!["source_asset_id"]!]),
            (["chapters", "0", "moment_ids"], [UUID().uuidString]),
            (["chapters", "0", "evidence_frame_ids"], [foreignFrame])
        ]
        let altered = try changed(original, mutations[index].0, mutations[index].1)
        #expect(throws: (any Error).self) { try adapter.admit(resultData: altered, request: request) }
    }

    @Test func incompletePerceptionCannotBecomeVisibleByChangingDeliveryLabels() throws {
        let (adapter, request, data) = try fixture("partial_perception_blocked")
        var altered = try changed(data, ["selected_memory_outcomes", "0", "visibility_state"], "VISIBLE_PREVIEW")
        altered = try changed(altered, ["chapters", "0", "publication_status"], "STAGED_PREVIEW_VALIDATED")
        altered = try changed(altered, ["delivery_state"], "READY_WITH_ITEM_BLOCKS")
        #expect(throws: (any Error).self) { try adapter.admit(resultData: altered, request: request) }
    }

    @Test(arguments: Array(0..<15))
    func inputVersionSpatialDateAndReferenceMutationsAreRejected(_ index: Int) throws {
        let (adapter, request, _) = try fixture("visible")
        let mutations: [([String], Any)] = [
            (["bundle_version"], "DIARY_ONE_APP_LIBRARY_BUNDLE_V03"),
            (["normalization", "spatial_transform"], "CENTER_CROP_ASPECT_FILL"),
            (["assets", "0", "frames", "0", "spatial_transform"], "CENTER_CROP_ASPECT_FILL"),
            (["assets", "0", "capture_time"], "2026-09-05T00:00:00Z"),
            (["assets", "0", "sequence_index"], 1),
            (["assets", "0", "sequence_index"], true),
            (["assets", "0", "frames", "0", "window_index"], 1),
            (["assets", "0", "frames", "0", "relative_path"], "../escape.jpg"),
            (["assets", "0", "frames", "0", "relative_path"], "/absolute.jpg"),
            (["assets", "0", "frames", "0", "relative_path"], "evidence/%2e%2e/escape.jpg"),
            (["assets", "0", "frames", "0", "sha256"], "bad-hash"),
            (["assets", "0", "frames", "0", "sample_role"], "WINDOW_EARLY"),
            (["session", "local_day"], "2026-09-05"),
            (["assets", "0", "original_included"], true),
            (["normalization", "evidence_profile_version"], "UNKNOWN_DURATION_PROFILE")
        ]
        let altered = try changed(request.manifestData, mutations[index].0, mutations[index].1)
        #expect(throws: (any Error).self) {
            try adapter.prepareRequest(manifestData: altered, expectedRawAssetIDs: request.rawAssetIDs)
        }
    }

    @Test func r2DurationProfilesRemainSequenceOnlyAndWindowBound() throws {
        let adapter = try X02V041ResearchAdapter(revision: .r2)
        let data = try resource("R2_duration_bundle")
        let ids = try rawIDs(data)
        _ = try adapter.prepareRequest(manifestData: data, expectedRawAssetIDs: ids)
        let assets = try json(data)["assets"] as! [[String: Any]]
        #expect(assets.map { ($0["frames"] as! [Any]).count } == [1, 3, 4, 8, 12])
        for (path, value) in [(["assets", "1", "frames", "0", "source_timestamp_ms"], 100_000),
                              (["assets", "2", "frames", "2", "window_index"], 0)] {
            let altered = try changed(data, path, value)
            #expect(throws: (any Error).self) { try adapter.prepareRequest(manifestData: altered, expectedRawAssetIDs: ids) }
        }
    }

    @Test func manifestWhitespaceIsAnIdentityChangeAndUnknownLocalAssetSetRejects() throws {
        let (adapter, request, data) = try fixture("visible")
        #expect(throws: (any Error).self) {
            try adapter.prepareRequest(manifestData: request.manifestData, expectedRawAssetIDs: [])
        }
        let changedRequest = try adapter.prepareRequest(manifestData: request.manifestData + Data("\n".utf8),
            expectedRawAssetIDs: request.rawAssetIDs)
        #expect(changedRequest.manifestSHA256 != request.manifestSHA256)
        #expect(throws: (any Error).self) { try adapter.admit(resultData: data, request: changedRequest) }
    }

    private func resource(_ name: String) throws -> Data {
        let url = try #require(Bundle(for: R2ResearchFixtureBundle.self).url(forResource: name, withExtension: "json"))
        return try Data(contentsOf: url)
    }
    private func rawIDs(_ data: Data) throws -> Set<UUID> {
        let value = try JSONDecoder().decode(ResearchJSONValue.self, from: data)
        return try Set(value.list("assets").map { try X02V041ResearchAdapter.assetUUID($0.text("asset_id")) })
    }
    private func fixture(_ name: String) throws -> (X02V041ResearchAdapter, ResearchRequestSnapshot, Data) {
        let adapter = try X02V041ResearchAdapter(revision: .r2)
        let manifest = try resource("R2_" + name + "_bundle")
        let request = try adapter.prepareRequest(manifestData: manifest, expectedRawAssetIDs: rawIDs(manifest))
        return (adapter, request, try resource("R2_" + name + "_result"))
    }
    private func json(_ data: Data) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
    private func changed(_ data: Data, _ path: [String], _ value: Any?) throws -> Data {
        func replace(_ original: Any, _ components: ArraySlice<String>) -> Any {
            guard let key = components.first else { return value ?? NSNull() }
            if var array = original as? [Any], let index = Int(key) {
                array[index] = replace(array[index], components.dropFirst()); return array
            }
            var object = original as! [String: Any]
            if components.count == 1, value == nil { object.removeValue(forKey: key) }
            else { object[key] = replace(object[key] ?? NSNull(), components.dropFirst()) }
            return object
        }
        return try JSONSerialization.data(withJSONObject: replace(json(data), path[...]), options: [.sortedKeys])
    }
}
