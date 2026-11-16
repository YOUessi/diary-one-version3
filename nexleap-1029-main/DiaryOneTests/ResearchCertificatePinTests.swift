import CryptoKit
import Foundation
import Testing
@testable import DiaryOneInternal

@Suite("Internal staging certificate pin")
struct ResearchCertificatePinTests {
    @Test("parses a SHA-256 pin and matches only the exact certificate bytes")
    func exactLeafMatch() throws {
        let certificate = Data("synthetic-certificate-der".utf8)
        let hex = SHA256.hash(data: certificate).map { String(format: "%02x", $0) }.joined()
        let pin = try ResearchCertificatePin(hexSHA256: "  \(hex.uppercased())\n")

        #expect(pin.matches(leafCertificateDER: certificate))
        #expect(!pin.matches(leafCertificateDER: certificate + Data([0])))
    }

    @Test("rejects missing, malformed and wrong-length pins", arguments: [
        "", "abc", String(repeating: "0", count: 63), String(repeating: "0", count: 65),
        String(repeating: "g", count: 64)
    ])
    func rejectsInvalid(_ value: String) {
        #expect(throws: ResearchTransportError.certificatePin) {
            _ = try ResearchCertificatePin(hexSHA256: value)
        }
    }

    @Test("rejects an empty destination host before creating a transport")
    func rejectsEmptyHost() throws {
        let pin = try ResearchCertificatePin(hexSHA256: String(repeating: "0", count: 64))
        #expect(throws: ResearchTransportError.configuration) {
            _ = try ResearchHTTPTransport.pinnedURLSession(pin: pin, host: "  ")
        }
    }
}
