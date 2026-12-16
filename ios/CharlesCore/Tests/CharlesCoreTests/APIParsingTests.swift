import XCTest
@testable import CharlesCore

final class APIParsingTests: XCTestCase {
    func testMeta() throws {
        let json = #"{"version":1760000000,"nDomains":12,"nUrls":3,"sizeBytes":138,"sha256":"abc"}"#
        let meta = try APIClient.decode(SnapshotMeta.self, from: Data(json.utf8))
        XCTAssertEqual(meta, SnapshotMeta(version: 1760000000, nDomains: 12, nUrls: 3, sizeBytes: 138, sha256: "abc"))
    }

    func testCheckVerdicts() throws {
        for (raw, expected) in [("malicious", Verdict.malicious), ("suspicious", .suspicious), ("unknown", .unknown)] {
            let r = try APIClient.decode(CheckResponse.self, from: Data(#"{"verdict":"\#(raw)","score":80}"#.utf8))
            XCTAssertEqual(r.asVerdict, expected)
        }
    }

    func testRejectsUnexpectedPayload() {
        XCTAssertThrowsError(try APIClient.decode(CheckResponse.self, from: Data(#"{"verdict":"evil","score":1}"#.utf8)))
        XCTAssertThrowsError(try APIClient.decode(SnapshotMeta.self, from: Data("<html>".utf8)))
    }

    func testRateLimitMapping() {
        let r = HTTPURLResponse(url: URL(string: "https://x.invalid")!, statusCode: 429, httpVersion: nil, headerFields: ["Retry-After": "120"])
        XCTAssertEqual(APIClient.error(for: r), .rateLimited(retryAfter: 120))
        XCTAssertEqual(APIClient.error(for: HTTPURLResponse(url: URL(string: "https://x.invalid")!, statusCode: 503, httpVersion: nil, headerFields: nil)), .server(status: 503))
    }

    func testBlockLogCapsAndClears() {
        let storage = SharedStorage(groupID: "group.test.invalid", overrideDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let log = BlockLog(storage: storage)
        for i in 0..<(BlockLog.maxEvents + 5) { log.record(host: "h\(i).example", verdict: .malicious) }
        XCTAssertEqual(log.events.count, BlockLog.maxEvents)
        XCTAssertEqual(log.total, BlockLog.maxEvents + 5)
        XCTAssertEqual(log.events.first?.host, "h\(BlockLog.maxEvents + 4).example")
        log.clear()
        XCTAssertEqual(log.total, 0)
        XCTAssertTrue(log.events.isEmpty)
    }

    func testLinkCheckerLocalLookup() throws {
        let storage = SharedStorage(groupID: "group.test.invalid", overrideDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let bad = Normalizer.hash8(of: "evil.example")
        try SnapshotFile.build(version: 1, domains: [bad], urls: []).write(to: storage.snapshotURL)
        try storage.writeJSONForTests(SnapshotInfo(version: 1, sha256: "x", etag: nil, nDomains: 1, nUrls: 0, updatedAt: Date()))
        let checker = LinkChecker(store: SnapshotStore(storage: storage, api: nil), api: nil)
        XCTAssertTrue(try checker.lookupLocally("https://www.EVIL.example/login?x=1").listedLocally)
        XCTAssertFalse(try checker.lookupLocally("https://ok.example").listedLocally)
        XCTAssertThrowsError(try checker.lookupLocally("   "))
        // L'hôte n'est normalisé qu'une fois (pas de 2e « www. » retiré).
        XCTAssertEqual(try checker.lookupLocally("https://www.www.exemple.fr/").host, "www.exemple.fr")
    }

    func testURLErrorMapping() {
        XCTAssertTrue(APIClient.map(URLError(.cancelled)) is CancellationError)
        XCTAssertEqual(APIClient.map(URLError(.notConnectedToInternet)) as? CharlesError, .offline)
        XCTAssertEqual(APIClient.map(URLError(.serverCertificateUntrusted)) as? CharlesError, .badResponse)
    }
}

extension SharedStorage {
    func writeJSONForTests(_ info: SnapshotInfo) throws { try writeJSON(info, to: infoURL) }
}
