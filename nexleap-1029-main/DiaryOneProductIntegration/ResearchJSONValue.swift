import Foundation

/// A lossless-in-type JSON value for the pinned research wire contract.
/// Bool is deliberately distinct from number; wire bytes are retained separately.
indirect enum ResearchJSONValue: Codable, Equatable, Sendable {
    case null, bool(Bool), number(Double), string(String)
    case array([ResearchJSONValue]), object([String: ResearchJSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let value = try? c.decode(Bool.self) { self = .bool(value) }
        else if let value = try? c.decode(Double.self) { self = .number(value) }
        else if let value = try? c.decode(String.self) { self = .string(value) }
        else if let value = try? c.decode([ResearchJSONValue].self) { self = .array(value) }
        else { self = .object(try c.decode([String: ResearchJSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case let .bool(v): try c.encode(v)
        case let .number(v): try c.encode(v)
        case let .string(v): try c.encode(v)
        case let .array(v): try c.encode(v)
        case let .object(v): try c.encode(v)
        }
    }

    var string: String? { if case let .string(v) = self { v } else { nil } }
    var number: Double? { if case let .number(v) = self { v } else { nil } }
    var array: [Self]? { if case let .array(v) = self { v } else { nil } }
    var object: [String: Self]? { if case let .object(v) = self { v } else { nil } }
    subscript(_ key: String) -> Self? { object?[key] }

    func required(_ key: String) throws -> Self {
        guard let value = self[key] else { throw ResearchAdmissionError.invalid("missing " + key) }
        return value
    }
    func text(_ key: String) throws -> String {
        guard let value = self[key]?.string else { throw ResearchAdmissionError.invalid("string " + key) }
        return value
    }
    func list(_ key: String) throws -> [Self] {
        guard let value = self[key]?.array else { throw ResearchAdmissionError.invalid("array " + key) }
        return value
    }
    func integer(_ key: String) throws -> Int {
        guard let value = self[key]?.number, value.isFinite, value.rounded() == value,
              value >= Double(Int.min), value < Double(Int.max) else {
            throw ResearchAdmissionError.invalid("integer " + key)
        }
        return Int(value)
    }
}

enum ResearchAdmissionError: Error, Equatable {
    case invalid(String)
    case contractResource
    case conflict
    case inaccessible
}
