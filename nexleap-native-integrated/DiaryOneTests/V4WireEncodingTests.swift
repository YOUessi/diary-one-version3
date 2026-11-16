import Foundation
import XCTest
@testable import DiaryOneInternal

final class V4WireEncodingTests: XCTestCase {
    private func part(name: String = "manifest", filename: String? = "bundle.json",
                      mime: String = "application/json", text: String = "{}") -> V4MultipartPart {
        .init(name: name, filename: filename, mime: mime, data: Data(text.utf8))
    }
    private static func serialized(_ body: V4MultipartBody) throws -> Data {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertTrue(FileManager.default.createFile(atPath: file.path, contents: nil))
        let handle = try FileHandle(forWritingTo: file)
        do { try body.write(to: handle); try handle.close() }
        catch { try? handle.close(); throw error }
        return try Data(contentsOf: file)
    }
    func testWireCountIncludesActualHeadersSeparatorsAndClosingBoundary() throws {
        let body = try V4MultipartBody(parts: [part(), part(name: "day_revision_id", filename: nil,
            mime: "text/plain", text: "revision")], boundary: "DiaryOne-Test")
        let bytes = try Self.serialized(body)
        XCTAssertEqual(bytes.count, body.byteCount)
        XCTAssertTrue(bytes.starts(with: Data("--DiaryOne-Test\r\n".utf8)))
        XCTAssertTrue(bytes.suffix(19) == Data("--DiaryOne-Test--\r\n".utf8))
        XCTAssertEqual(String(decoding: bytes, as: UTF8.self).components(separatedBy: "Content-Disposition:").count - 1, 2)
    }
    func testUnicodeFilenameUsesUTF8ByteSize() throws {
        let body = try V4MultipartBody(parts: [part(filename: "湖边照片.jpg", text: "湖边")], boundary: "Test")
        let bytes = try Self.serialized(body)
        XCTAssertEqual(body.byteCount, bytes.count)
        XCTAssertTrue(String(decoding: bytes, as: UTF8.self).contains("filename=\"湖边照片.jpg\""))
    }
    func testExactWireLimitIsAcceptedAndOneByteLessIsRejected() throws {
        let parts = [part()], size = try V4MultipartBody(parts: parts, boundary: "Test").byteCount
        XCTAssertNoThrow(try V4MultipartBody(parts: parts, boundary: "Test", maximumBytes: size))
        XCTAssertThrowsError(try V4MultipartBody(parts: parts, boundary: "Test", maximumBytes: size - 1)) { error in
            guard case V4IntegrationError.resourceLimit = error else { return XCTFail("Expected wire capacity error") }
        }
    }
    func testPayloadOnlyBudgetCannotBypassFramingOverhead() {
        XCTAssertThrowsError(try V4MultipartBody(parts: [part()], boundary: "Test", maximumBytes: 2))
    }
    func testClosingBoundaryAlsoConsumesCapacityForEmptyParts() throws {
        let body = try V4MultipartBody(parts: [], boundary: "Test")
        XCTAssertEqual(try Self.serialized(body), Data("--Test--\r\n".utf8))
        XCTAssertThrowsError(try V4MultipartBody(parts: [], boundary: "Test", maximumBytes: 0))
    }
    func testParameterControlsAndQuotedHeaderInjectionAreRejected() {
        for value in ["bad\r\nInjected: yes", "bad\"name", "bad\\name", "bad\u{0000}"] {
            XCTAssertThrowsError(try V4MultipartBody(parts: [part(name: value)], boundary: "Test"))
            XCTAssertThrowsError(try V4MultipartBody(parts: [part(filename: value)], boundary: "Test"))
        }
    }
    func testMimeHeaderInjectionAndInvalidBoundaryAreRejected() {
        XCTAssertThrowsError(try V4MultipartBody(parts: [part(mime: "image/jpeg\r\nInjected: yes")], boundary: "Test"))
        for value in ["", "bad\r\n", "边界", String(repeating: "a", count: 71)] {
            XCTAssertThrowsError(try V4MultipartBody(parts: [part()], boundary: value))
        }
    }
    func testCancelledWriteDoesNotProduceCompleteUploadBody() async throws {
        let body = try V4MultipartBody(parts: [part()], boundary: "Test")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            do { _ = try Self.serialized(body); XCTFail("Cancelled upload") }
            catch is CancellationError {}
        }
        try await task.value
    }
    private struct Receipt: Decodable { let ok: Bool }
    func testValidResponseStillDecodes() throws {
        let value = try V4ResponseDecoder.decode(Receipt.self, from: Data(#"{"ok":true}"#.utf8), maximumBytes: 100)
        XCTAssertTrue(value.ok)
    }
    func testBrokenJSONBecomesInvalidResponse() {
        assertInvalid(Data("{".utf8))
    }
    func testMissingOrWrongTypedFieldsBecomeInvalidResponse() {
        assertInvalid(Data("{}".utf8))
        assertInvalid(Data(#"{"ok":"true"}"#.utf8))
    }
    func testOversizedResponseBecomesInvalidResponse() {
        assertInvalid(Data(#"{"ok":true}"#.utf8), maximumBytes: 2)
    }
    func testResponseBoundaryIsInclusive() throws {
        let bytes = Data(#"{"ok":true}"#.utf8)
        XCTAssertTrue(try V4ResponseDecoder.decode(Receipt.self, from: bytes, maximumBytes: bytes.count).ok)
    }
    private func assertInvalid(_ data: Data, maximumBytes: Int = 100, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try V4ResponseDecoder.decode(Receipt.self, from: data, maximumBytes: maximumBytes), file: file, line: line) { error in
            guard case V4IntegrationError.invalidResponse = error else { return XCTFail("Expected invalid response", file: file, line: line) }
        }
    }
}
