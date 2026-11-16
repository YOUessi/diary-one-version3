import Foundation

/// Count the exact body sent to the BFF, including UTF-8 headers and framing.
struct V4MultipartBody: Sendable {
    struct Segment: Sendable { let header: Data; let body: Data }
    let segments: [Segment]
    let closing: Data
    let byteCount: Int

    init(parts: [V4MultipartPart], boundary: String, maximumBytes: Int = 128 * 1_024 * 1_024) throws {
        guard maximumBytes >= 0, !boundary.isEmpty, boundary.utf8.count <= 70,
              boundary.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else {
            throw V4IntegrationError.configuration
        }
        var segments: [Segment] = [], total = 0
        func account(_ size: Int) throws {
            guard size <= maximumBytes - total else { throw V4IntegrationError.resourceLimit }
            total += size
        }
        for part in parts {
            guard !part.name.isEmpty, Self.safeParameter(part.name),
                  part.filename.map(Self.safeParameter) ?? true,
                  !part.mime.isEmpty, part.mime.unicodeScalars.allSatisfy({ (32...126).contains(Int($0.value)) }) else {
                throw V4IntegrationError.invalidResponse
            }
            var text = "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(part.name)\""
            if let filename = part.filename { text += "; filename=\"\(filename)\"" }
            text += "\r\nContent-Type: \(part.mime)\r\n\r\n"
            let header = Data(text.utf8)
            try account(header.count); try account(part.data.count); try account(2)
            segments.append(.init(header: header, body: part.data))
        }
        let closing = Data("--\(boundary)--\r\n".utf8)
        try account(closing.count)
        self.segments = segments; self.closing = closing; self.byteCount = total
    }

    func write(to handle: FileHandle) throws {
        for segment in segments {
            try Task.checkCancellation()
            try handle.write(contentsOf: segment.header)
            try handle.write(contentsOf: segment.body)
            try handle.write(contentsOf: Data("\r\n".utf8))
        }
        try Task.checkCancellation()
        try handle.write(contentsOf: closing)
        try handle.synchronize()
    }

    private static func safeParameter(_ text: String) -> Bool {
        !text.contains(where: { "\"\\".contains($0) }) &&
            text.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
    }
}

enum V4ResponseDecoder {
    /// Invalid server payloads must stop the queue, not masquerade as offline.
    static func decode<T: Decodable>(_ type: T.Type, from data: Data, maximumBytes: Int) throws -> T {
        try Task.checkCancellation()
        guard maximumBytes >= 0 else { throw V4IntegrationError.configuration }
        guard data.count <= maximumBytes else { throw V4IntegrationError.invalidResponse }
        do { return try JSONDecoder().decode(type, from: data) }
        catch is DecodingError { throw V4IntegrationError.invalidResponse }
    }
}
