import Foundation
import Testing
@testable import DiaryOneInternal

struct PinnedResearchSchemaTests {
    @Test func hashAndUnsupportedKeywordsFailClosed() throws {
        let data = Data(#"{"type":"string"}"#.utf8)
        #expect(throws: ResearchAdmissionError.contractResource) { try PinnedResearchSchema(data: data, sha256: "wrong") }
        let unsupported = Data(#"{"type":"string","maxLength":4}"#.utf8)
        #expect(throws: (any Error).self) { try PinnedResearchSchema(data: unsupported, sha256: PinnedResearchSchema.digest(unsupported)) }
    }

    @Test func BoolNumberAndNullAreDifferent() throws {
        let numbers = try schema(#"{"type":"integer","minimum":0,"maximum":3}"#)
        try numbers.validate(.number(1))
        for bad: ResearchJSONValue in [.bool(true), .null, .number(1.5), .number(-1), .number(4)] {
            #expect(throws: (any Error).self) { try numbers.validate(bad) }
        }
        let constant = try schema(#"{"const":false}"#)
        #expect(throws: (any Error).self) { try constant.validate(.number(0)) }
        try schema(#"{"type":["integer","null"],"minimum":1}"#).validate(.null)
    }

    @Test func RequiredNullAndUnknownPropertiesAreChecked() throws {
        let s = try schema(#"{"type":"object","required":["date"],"properties":{"date":{"const":null}},"additionalProperties":false}"#)
        try s.validate(.object(["date": .null]))
        #expect(throws: (any Error).self) { try s.validate(.object([:])) }
        #expect(throws: (any Error).self) { try s.validate(.object(["date": .null, "invented": .bool(true)])) }
    }

    @Test func ConditionalQualificationAndAlternativesAreChecked() throws {
        let s = try schema(#"{"if":{"properties":{"visible":{"const":true}},"required":["visible"]},"then":{"properties":{"ready":{"const":true}},"required":["ready"]}}"#)
        try s.validate(.object(["visible": .bool(false)]))
        try s.validate(.object(["visible": .bool(true), "ready": .bool(true)]))
        #expect(throws: (any Error).self) { try s.validate(.object(["visible": .bool(true), "ready": .bool(false)])) }
        let one = try schema(#"{"oneOf":[{"type":"number"},{"type":"integer"}]}"#)
        try one.validate(.number(1.5))
        #expect(throws: (any Error).self) { try one.validate(.number(1)) }
        try schema(#"{"anyOf":[{"const":1},{"const":2}]}"#).validate(.number(2))
    }

    @Test func ReferencesArrayBoundsContainsAndUniquenessAreChecked() throws {
        let s = try schema(##"{"$defs":{"id":{"type":"integer","minimum":0}},"type":"array","minItems":2,"maxItems":3,"uniqueItems":true,"items":{"$ref":"#/$defs/id"},"contains":{"const":1},"minContains":1}"##)
        try s.validate(.array([.number(0), .number(1)]))
        for bad: ResearchJSONValue in [.array([.number(0)]), .array([.number(0), .number(2)]),
            .array([.number(1), .number(1)]), .array([.number(0), .number(1), .number(2), .number(3)]),
            .array([.number(1), .number(-1)])] {
            #expect(throws: (any Error).self) { try s.validate(bad) }
        }
    }

    @Test func StringScalarLengthPatternAndUUIDFormatAreChecked() throws {
        let s = try schema(#"{"type":"string","minLength":2,"pattern":"^a"}"#)
        try s.validate(.string("ab"))
        #expect(throws: (any Error).self) { try s.validate(.string("a")) }
        #expect(throws: (any Error).self) { try s.validate(.string("ba")) }
        let uuid = try schema(#"{"type":"string","format":"uuid"}"#)
        try uuid.validate(.string(UUID().uuidString))
        #expect(throws: (any Error).self) { try uuid.validate(.string("not-uuid")) }
        // JSON Schema counts Unicode scalar values, not Swift grapheme clusters.
        try schema(#"{"minLength":2}"#).validate(.string("e\u{301}"))
    }

    @Test func PinnedResourcesAndIdentityAreAvailableInAppBundle() throws {
        _ = try X02V041ResearchAdapter()
    }

    private func schema(_ text: String) throws -> PinnedResearchSchema {
        let data = Data(text.utf8)
        return try PinnedResearchSchema(data: data, sha256: PinnedResearchSchema.digest(data))
    }
}
