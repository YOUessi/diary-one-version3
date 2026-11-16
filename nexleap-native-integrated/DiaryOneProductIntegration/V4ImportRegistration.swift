import Foundation
import Observation

/// Durable bridge between an observed import receipt and the generation queue.
/// No networking, model work or original-media deletion happens in this store.
@MainActor @Observable final class V4ImportRegistration {
    struct Ticket { let day: LocalDay; let version: String }
    private struct State: Codable {
        let scope: String
        let version: Int
        var pending: [String: String] = [:]
        var recentReceipts: [String] = []
    }
    private let file: URL
    private let scope: String
    private var state: State
    private var loaded = false
    private(set) var isDraining = false
    var hasPending: Bool { !state.pending.isEmpty }

    init(scope: String, file: URL) {
        self.scope = scope; self.file = file; self.state = State(scope: scope, version: 1)
    }

    func restore() throws {
        guard !loaded else { return }
        if FileManager.default.fileExists(atPath: file.path) {
            let info = try file.resourceValues(forKeys: [.fileSizeKey, .isSymbolicLinkKey])
            guard info.isSymbolicLink != true, (info.fileSize ?? 0) <= 1_024 * 1_024 else {
                throw V4IntegrationError.invalidResponse
            }
            let saved = try JSONDecoder().decode(State.self, from: Data(contentsOf: file))
            guard saved.scope == scope else { throw V4IntegrationError.unauthorized }
            guard saved.version == 1, saved.recentReceipts.count <= 256,
                  saved.recentReceipts.allSatisfy({ $0.count == 64 && $0.allSatisfy { "0123456789abcdef".contains($0) } }),
                  saved.pending.allSatisfy({ Self.validDay($0.key) && UUID(uuidString: $0.value) != nil }) else {
                throw V4IntegrationError.invalidResponse
            }
            state = saved
        }
        loaded = true
    }

    func enqueue(_ assets: [RawAsset]) throws {
        try restore()
        guard !assets.isEmpty else { return }
        let days = Set(assets.map(\.localDay))
        guard days.allSatisfy({ Self.validDay($0.rawValue) }) else { throw V4IntegrationError.invalidLocalMedia }
        let receipt = PinnedResearchSchema.digest(Data((scope + ":" +
            assets.map { $0.id.uuidString.lowercased() }.sorted().joined(separator: ",")).utf8))
        guard !state.recentReceipts.contains(receipt) else {
            // A previous enqueue may have mutated RAM before a failed write.
            // Never let marker recovery discard its only durable receipt then.
            try persist()
            return
        }
        for day in days { state.pending[day.rawValue] = UUID().uuidString.lowercased() }
        state.recentReceipts.append(receipt)
        state.recentReceipts = Array(state.recentReceipts.suffix(256))
        // Retain in-memory pending tickets too if disk writing fails, so Retry
        // can flush them before draining. Do not mark a receipt as a cloud job.
        try persist()
    }

    func begin() throws -> Bool {
        try restore()
        guard !isDraining, hasPending else { return false }
        try persist()
        isDraining = true
        return true
    }
    func finish() { isDraining = false }
    func renew(_ ticket: Ticket) throws {
        guard state.pending[ticket.day.rawValue] == ticket.version else { return }
        state.pending[ticket.day.rawValue] = UUID().uuidString.lowercased()
        try persist()
    }
    func next() -> Ticket? {
        guard let day = state.pending.keys.sorted().first, let version = state.pending[day] else { return nil }
        return Ticket(day: LocalDay(rawValue: day), version: version)
    }
    func acknowledge(_ ticket: Ticket) throws {
        guard state.pending[ticket.day.rawValue] == ticket.version else { return }
        state.pending.removeValue(forKey: ticket.day.rawValue)
        // The real generation input must be durable BEFORE this acknowledgment.
        // A crash with this older marker still present is handled by idempotent
        // persistRegisteredIntent instead of generating a replacement revision ID.
        try persist()
    }

    private func persist() throws {
        let bytes = try JSONEncoder().encode(state)
        guard bytes.count <= 1_024 * 1_024 else { throw V4IntegrationError.resourceLimit }
        let parent = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        var directory = parent, values = URLResourceValues(); values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        try bytes.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    private static func validDay(_ day: String) -> Bool {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"; formatter.isLenient = false
        guard day.count == 10, let date = formatter.date(from: day) else { return false }
        return formatter.string(from: date) == day
    }
}
