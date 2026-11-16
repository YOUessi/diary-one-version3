import CryptoKit
import Foundation

private final class ResearchSchemaResources: NSObject {}

/// Implements only the keywords present in the pinned contracts. Unknown schema
/// keywords fail closed. This is not a general Draft 2020-12 implementation.
struct PinnedResearchSchema: Sendable {
    let root: ResearchJSONValue
    private static let annotations: Set<String> = ["$schema", "$id", "title", "description", "deprecated"]
    private static let keywords: Set<String> = ["$defs", "$ref", "type", "const", "enum", "required",
        "properties", "additionalProperties", "allOf", "anyOf", "oneOf", "if", "then",
        "items", "contains", "minContains", "uniqueItems", "minItems", "maxItems",
        "minimum", "maximum", "minLength", "pattern", "format"]

    init(data: Data, sha256: String) throws {
        guard Self.digest(data) == sha256 else { throw ResearchAdmissionError.contractResource }
        root = try JSONDecoder().decode(ResearchJSONValue.self, from: data)
        try Self.checkSupported(root)
    }

    static func bundled(_ name: String, sha256: String) throws -> Self {
        guard let url = Bundle(for: ResearchSchemaResources.self).url(forResource: name, withExtension: "json") else {
            throw ResearchAdmissionError.contractResource
        }
        return try Self(data: Data(contentsOf: url), sha256: sha256)
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func checkSupported(_ schema: ResearchJSONValue) throws {
        guard let object = schema.object else { throw ResearchAdmissionError.contractResource }
        guard Set(object.keys).isSubset(of: keywords.union(annotations)) else {
            throw ResearchAdmissionError.invalid("unsupported schema keyword")
        }
        if let format = object["format"] { guard format == .string("uuid") else { throw ResearchAdmissionError.contractResource } }
        for key in ["$defs", "properties"] {
            for child in object[key]?.object?.values ?? [:].values { try checkSupported(child) }
        }
        for key in ["allOf", "anyOf", "oneOf"] {
            for child in object[key]?.array ?? [] { try checkSupported(child) }
        }
        for key in ["if", "then", "items", "contains"] {
            if let child = object[key] { try checkSupported(child) }
        }
        if let additional = object["additionalProperties"], additional != .bool(false), additional != .bool(true) {
            try checkSupported(additional)
        }
        if let pattern = object["pattern"]?.string { _ = try NSRegularExpression(pattern: pattern) }
    }

    func validate(_ value: ResearchJSONValue) throws { try validate(root, value, "$", 0) }

    private func resolve(_ reference: String) throws -> ResearchJSONValue {
        guard reference.hasPrefix("#/") else { throw ResearchAdmissionError.contractResource }
        var value = root
        for part in reference.dropFirst(2).split(separator: "/") {
            value = try value.required(String(part).replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~"))
        }
        return value
    }

    private func matches(_ schema: ResearchJSONValue, _ value: ResearchJSONValue, _ path: String, _ depth: Int) -> Bool {
        (try? validate(schema, value, path, depth)) != nil
    }

    private func validate(_ schema: ResearchJSONValue, _ value: ResearchJSONValue, _ path: String, _ depth: Int) throws {
        guard depth < 96 else { throw ResearchAdmissionError.invalid("schema depth limit") }
        func require(_ condition: Bool, _ key: String) throws {
            guard condition else { throw ResearchAdmissionError.invalid(path + ": " + key) }
        }
        if let reference = schema["$ref"]?.string { try validate(resolve(reference), value, path, depth + 1) }
        for child in schema["allOf"]?.array ?? [] { try validate(child, value, path, depth + 1) }
        if let alternatives = schema["anyOf"]?.array {
            try require(alternatives.contains { matches($0, value, path, depth + 1) }, "anyOf")
        }
        if let alternatives = schema["oneOf"]?.array {
            try require(alternatives.filter { matches($0, value, path, depth + 1) }.count == 1, "oneOf")
        }
        if let condition = schema["if"], matches(condition, value, path, depth + 1), let consequent = schema["then"] {
            try validate(consequent, value, path, depth + 1)
        }
        if let constant = schema["const"] { try require(value == constant, "const") }
        if let values = schema["enum"]?.array { try require(values.contains(value), "enum") }
        if let type = schema["type"] {
            let types = type.array ?? [type]
            try require(types.contains { Self.hasType(value, $0.string ?? "") }, "type")
        }
        if let object = value.object {
            for key in schema["required"]?.array ?? [] { try require(object[key.string ?? ""] != nil, "required " + (key.string ?? "")) }
            let properties = schema["properties"]?.object ?? [:]
            for (key, child) in object {
                if let rule = properties[key] { try validate(rule, child, path + "." + key, depth + 1) }
                else if let additional = schema["additionalProperties"] {
                    if additional == .bool(false) { try require(false, "additional property " + key) }
                    else if additional != .bool(true) { try validate(additional, child, path + "." + key, depth + 1) }
                }
            }
        }
        if let values = value.array {
            if let min = schema["minItems"]?.number { try require(Double(values.count) >= min, "minItems") }
            if let max = schema["maxItems"]?.number { try require(Double(values.count) <= max, "maxItems") }
            if schema["uniqueItems"] == .bool(true) {
                for index in values.indices { try require(!values[..<index].contains(values[index]), "uniqueItems") }
            }
            if let item = schema["items"] {
                for (index, child) in values.enumerated() { try validate(item, child, path + "[\(index)]", depth + 1) }
            }
            if let item = schema["contains"] {
                let count = values.filter { matches(item, $0, path, depth + 1) }.count
                try require(Double(count) >= (schema["minContains"]?.number ?? 1), "contains")
            }
        }
        if let number = value.number {
            if let min = schema["minimum"]?.number { try require(number >= min, "minimum") }
            if let max = schema["maximum"]?.number { try require(number <= max, "maximum") }
        }
        if let text = value.string {
            if let min = schema["minLength"]?.number { try require(Double(text.unicodeScalars.count) >= min, "minLength") }
            if let pattern = schema["pattern"]?.string {
                let expression = try NSRegularExpression(pattern: pattern)
                try require(expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil, "pattern")
            }
            if schema["format"] == .string("uuid") { try require(UUID(uuidString: text) != nil && text.count == 36, "uuid") }
        }
    }

    private static func hasType(_ value: ResearchJSONValue, _ type: String) -> Bool {
        switch (value, type) {
        case (.null, "null"), (.bool, "boolean"), (.string, "string"), (.array, "array"), (.object, "object"), (.number, "number"): return true
        case let (.number(number), "integer"): return number.isFinite && number.rounded() == number
        default: return false
        }
    }
}
