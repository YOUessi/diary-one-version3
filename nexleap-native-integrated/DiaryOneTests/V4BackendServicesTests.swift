import XCTest
import UIKit
@testable import DiaryOneInternal

final class V4BackendServicesTests: XCTestCase {
    private func jpeg() throws -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 10))
        let image = renderer.image { context in
            UIColor.green.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 10))
        }
        return try XCTUnwrap(image.jpegData(compressionQuality: 0.8))
    }
    func testCollageRejectsTruncationAndPreservesEveryOrderedInput() throws {
        let data = try jpeg()
        XCTAssertThrowsError(try V4BackendServices.collageParts([]))
        XCTAssertThrowsError(try V4BackendServices.collageParts(Array(repeating: data, count: 5)))
        let parts = try V4BackendServices.collageParts(Array(repeating: data, count: 4))
        XCTAssertEqual(parts.map(\.name), ["image_count", "image_0", "image_1", "image_2", "image_3"])
        XCTAssertTrue(parts.dropFirst().allSatisfy { $0.data == data })
        XCTAssertThrowsError(try V4BackendServices.collageParts([Data("corrupt".utf8)]))
    }
    func testRemoteSemanticResultsRequireExpectedDimensionAndCount() throws {
        func response(vector: [Double], count: Int = 1) -> V4BackendServices.SemanticAnalysis {
            .init(modelId: "remote-model", degraded: false, results: (0..<count).map { _ in
                .init(vector: vector, classifications: [])
            })
        }
        let valid = [1.0] + Array(repeating: 0.0, count: 511)
        XCTAssertNoThrow(try response(vector: valid).validate(count: 1))
        XCTAssertThrowsError(try response(vector: valid).validate(count: 2))
        XCTAssertThrowsError(try response(vector: [1.0]).validate(count: 1))
        XCTAssertThrowsError(try response(vector: Array(repeating: 0, count: 512)).validate(count: 1))
        XCTAssertThrowsError(try response(vector: [.nan] + Array(repeating: 0, count: 511)).validate(count: 1))
    }
    func testLegacyOrMissingAlgorithmPolicyDoesNotPassNativeReadiness() throws {
        func health(policy: String?, revision: String? = "REGION_ACTIVITY_THEME_GROUPS_V08_R6_06",
                    path: String? = "/x02/v0.4.1/preview") throws -> V4BackendServices.Health {
            var algorithm: [String: Any] = ["reachable": true, "modelReady": true,
                "schemaVersion": "DIARY_ONE_X02_PRODUCT_PREVIEW_V01"]
            algorithm["editorPolicy"] = policy
            algorithm["editorRevision"] = revision
            algorithm["previewPath"] = path
            let data = try JSONSerialization.data(withJSONObject: ["status": "ok", "x02": algorithm])
            return try JSONDecoder().decode(V4BackendServices.Health.self, from: data)
        }
        XCTAssertFalse(try health(policy: nil).supportsNativeV08)
        XCTAssertFalse(try health(policy: "LEGACY_V04_1").supportsNativeV08)
        XCTAssertTrue(try health(policy: "EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08").supportsNativeV08)
        XCTAssertFalse(try health(policy: "EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08", revision: nil).supportsNativeV08)
        XCTAssertFalse(try health(policy: "EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08", revision: "REGION_ACTIVITY_THEME_GROUPS_V08_R6_02").supportsNativeV08)
        XCTAssertFalse(try health(policy: "EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08", path: nil).supportsNativeV08)
        XCTAssertFalse(try health(policy: "EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08", path: "/x02/v0.4.1/run-sidecar").supportsNativeV08)
    }
    func testAuditRejectsInvalidNumbersAndExcessiveProbeCountBeforeEncoding() {
        func route(_ probes: [V4BackendServices.SemanticRoute.Probe]) -> V4BackendServices.SemanticRoute {
            .init(duration_ms: 9000, profile_id: "diagnostic", model_id: "test-model", analyzer_degraded: false, probes: probes)
        }
        let valid = V4BackendServices.SemanticRoute.Probe(requested_ms: 0, actual_pts_ms: 0, vector: [1], classifications: [])
        XCTAssertNoThrow(try route([valid]).validate())
        XCTAssertThrowsError(try route([]).validate())
        XCTAssertThrowsError(try route(Array(repeating: valid, count: 129)).validate())
        let bad = V4BackendServices.SemanticRoute.Probe(requested_ms: 0, actual_pts_ms: 0, vector: [.infinity], classifications: [])
        XCTAssertThrowsError(try route([bad]).validate())
    }

    func testExpandedUploadRequiresBothBFFAndAlgorithmCapacityDeclarations() throws {
        let capacity: [String: Any] = ["version": "NATIVE_SINGLE_JOB_V2", "max_assets": 240,
            "max_frames": 512, "max_windows": 320, "max_feature_bytes": 8 * 1_024 * 1_024,
            "max_request_bytes": 128 * 1_024 * 1_024]
        func decode(_ outer: [String: Any]?, _ algorithm: [String: Any]?) throws -> V4BackendServices.Health {
            var body: [String: Any] = ["status": "ok", "x02": ["reachable": true, "uploadCapacity": algorithm ?? [:]]]
            if let outer { body["upload_capacity"] = outer }
            // Omission is compatible with old diagnostic JSON; an empty object is not.
            if algorithm == nil { body["x02"] = ["reachable": true] }
            return try JSONDecoder().decode(V4BackendServices.Health.self, from: JSONSerialization.data(withJSONObject: body))
        }
        XCTAssertFalse(try decode(nil, nil).supportsNativeUploadCapacity)
        XCTAssertFalse(try decode(capacity, nil).supportsNativeUploadCapacity)
        XCTAssertFalse(try decode(nil, capacity).supportsNativeUploadCapacity)
        XCTAssertTrue(try decode(capacity, capacity).supportsNativeUploadCapacity)
        var old = capacity; old["max_frames"] = 128
        XCTAssertFalse(try decode(capacity, old).supportsNativeUploadCapacity)
    }
}
