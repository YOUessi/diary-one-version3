import Foundation

/// A disposable per-account optimization. Every caller still verifies the
/// original and renders current evidence before looking up its exact pixels.
actor V4FeatureCache {
    static let preprocessing = "MOBILECLIP_PIL_RGB_SHORT269_CENTER256_V1"
    private let root: URL
    private let maximumEntries: Int
    private let maximumBytes: Int
    private struct Entry: Codable {
        let version: Int
        let imageHash: String
        let modelHash: String
        let preprocessing: String
        let vector: [Float]
        let vectorHash: String
    }

    init(root: URL, maximumEntries: Int = 256, maximumBytes: Int = 8 * 1_024 * 1_024) {
        self.root = root
        self.maximumEntries = max(1, maximumEntries)
        self.maximumBytes = max(1, maximumBytes)
    }

    nonisolated static func key(jpeg: Data, modelHash: String, preprocessing: String) -> String {
        let imageHash = PinnedResearchSchema.digest(jpeg)
        return PinnedResearchSchema.digest(Data("feature-v1:\(imageHash):\(modelHash):\(preprocessing)".utf8))
    }
    nonisolated private static func valid(_ vector: [Float]) -> Bool {
        guard vector.count == 512, vector.allSatisfy(\.isFinite) else { return false }
        let norm = vector.reduce(0.0) { $0 + Double($1) * Double($1) }
        return norm.isFinite && abs(norm - 1) < 0.01
    }
    nonisolated private static func vectorHash(_ vector: [Float]) -> String {
        // Fixed little-endian representation, independent of JSON float spelling.
        var bytes = Data()
        for value in vector {
            var bits = value.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { bytes.append(contentsOf: $0) }
        }
        return PinnedResearchSchema.digest(bytes)
    }

    func embedding(jpeg: Data, modelHash: String = V4MobileCLIP.modelHash,
                   preprocessing: String = V4FeatureCache.preprocessing,
                   compute: @Sendable (Data) async throws -> [Float]) async throws -> [Float] {
        try Task.checkCancellation()
        let imageHash = PinnedResearchSchema.digest(jpeg)
        let file = root.appendingPathComponent(Self.key(jpeg: jpeg, modelHash: modelHash,
            preprocessing: preprocessing) + ".json")
        if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 64 * 1_024,
           let bytes = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode(Entry.self, from: bytes),
           saved.version == 1, saved.imageHash == imageHash, saved.modelHash == modelHash,
           saved.preprocessing == preprocessing, Self.valid(saved.vector),
           saved.vectorHash == Self.vectorHash(saved.vector) {
            try Task.checkCancellation()
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
            return saved.vector
        }
        // Invalid cache entries never become evidence. Recompute from the current JPEG.
        try? FileManager.default.removeItem(at: file)
        let vector = try await compute(jpeg)
        try Task.checkCancellation()
        guard Self.valid(vector) else { throw V4IntegrationError.invalidResponse }
        let entry = Entry(version: 1, imageHash: imageHash, modelHash: modelHash,
            preprocessing: preprocessing, vector: vector, vectorHash: Self.vectorHash(vector))
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            var directory = root, values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            try JSONEncoder().encode(entry).write(to: file,
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            try prune()
        } catch {
            // Cache storage is optional; a valid fresh inference remains usable.
            // Input, model and inference failures above are deliberately not swallowed.
        }
        return vector
    }

    private func prune() throws {
        let files = try FileManager.default.contentsOfDirectory(at: root,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])
            .filter { $0.pathExtension == "json" }
        var rows: [(url: URL, bytes: Int, modified: Date)] = []
        for file in files {
            let info = try file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            rows.append((file, info.fileSize ?? 0, info.contentModificationDate ?? .distantPast))
        }
        rows.sort { left, right in
            if left.modified == right.modified { return left.url.lastPathComponent < right.url.lastPathComponent }
            return left.modified < right.modified
        }
        var count = rows.count, bytes = rows.reduce(0) { $0 + $1.bytes }
        for row in rows {
            guard count > maximumEntries || bytes > maximumBytes else { break }
            try FileManager.default.removeItem(at: row.url)
            count -= 1; bytes -= row.bytes
        }
    }
}
