import XCTest
@testable import CharlesCore

final class NormalizationTests: XCTestCase {
    struct Vector: Decodable { let kind: String; let input: String; let normalized: String; let hash8: String }
    struct File: Decodable { let vectors: [Vector] }

    /// Source unique de vérité : tests/vectors.json du backend (à la racine du dépôt).
    static func loadVectors() throws -> [Vector] {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tests/vectors.json")
        return try JSONDecoder().decode(File.self, from: Data(contentsOf: url)).vectors
    }

    func testAllBackendVectors() throws {
        let vectors = try Self.loadVectors()
        XCTAssertEqual(vectors.count, 44, "le fichier de vecteurs a changé : vérifier")
        for v in vectors {
            let normalized = try v.kind == "domain" ? Normalizer.normalizeDomain(v.input) : Normalizer.normalizeURL(v.input)
            XCTAssertEqual(normalized, v.normalized, "\(v.kind) \(v.input)")
            XCTAssertEqual(Normalizer.hash8(of: normalized).hex, v.hash8, "hash \(v.kind) \(v.input)")
        }
    }

    func testEmptyHostThrows() {
        XCTAssertThrowsError(try Normalizer.normalizeDomain("  "))
        XCTAssertThrowsError(try Normalizer.normalizeURL("https:///path"))
    }
}
