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

    func testAnalysis() throws {
        let json = #"""
        {"score":12,"verdict":"malicious","host":"paypa1.com","finalUrl":null,"partial":true,
         "signals":[{"id":"typosquat","severity":"danger","impact":-45,"title":"Imitation","detail":"d"},
                    {"id":"old_domain","severity":"good","impact":15,"title":"Ancien","detail":"d"}]}
        """#
        let a = try APIClient.decode(LinkAnalysis.self, from: Data(json.utf8))
        XCTAssertEqual(a.score, 12)
        XCTAssertEqual(a.asVerdict, .malicious)
        XCTAssertTrue(a.partial)
        XCTAssertNil(a.finalUrl)
        XCTAssertEqual(a.signals.map(\.severity), [.danger, .good])
        // Le serveur ne renvoie jamais « unknown » en analyse : un verdict inconnu est une réponse invalide.
        XCTAssertThrowsError(try APIClient.decode(LinkAnalysis.self, from: Data(json.replacingOccurrences(of: "malicious", with: "unknown").utf8)))
    }

    func testPreview() throws {
        let json = #"{"host":"paypa1.com","signals":[{"id":"typosquat","severity":"danger","impact":-45,"title":"Imitation","detail":"d"}]}"#
        let p = try APIClient.decode(LinkPreview.self, from: Data(json.utf8))
        XCTAssertEqual(p.host, "paypa1.com")
        XCTAssertEqual(p.signals.map(\.severity), [.danger])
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
        XCTAssertTrue(try checker.link(for: "evil.example").listedLocally)
        // L'hôte n'est normalisé qu'une fois (pas de 2e « www. » retiré).
        XCTAssertEqual(try checker.lookupLocally("https://www.www.exemple.fr/").host, "www.exemple.fr")
        // Tri de l'extension : seul un lien listé est retenu, une saisie invalide n'est jamais bloquée.
        XCTAssertEqual(checker.listedForNavigation("https://evil.example/x")?.host, "evil.example")
        XCTAssertNil(checker.listedForNavigation("https://ok.example"))
        XCTAssertNil(checker.listedForNavigation("   "))
    }

    func testLinkWithoutSnapshotIsNotListed() throws {
        let storage = SharedStorage(groupID: "group.test.invalid", overrideDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let checker = LinkChecker(store: SnapshotStore(storage: storage, api: nil), api: nil)
        XCTAssertThrowsError(try checker.lookupLocally("https://ok.example")) { XCTAssertEqual($0 as? CharlesError, .noSnapshot) }
        XCTAssertThrowsError(try checker.lookupLocally("   ")) { XCTAssertEqual($0 as? CharlesError, .invalidInput) }
        XCTAssertFalse(try checker.link(for: "https://ok.example").listedLocally)
    }

    func testURLErrorMapping() {
        XCTAssertTrue(APIClient.map(URLError(.cancelled)) is CancellationError)
        XCTAssertEqual(APIClient.map(URLError(.notConnectedToInternet)) as? CharlesError, .offline)
        // Délai dépassé ≠ pas de réseau : jamais « Pas de réseau » ni nouvel essai automatique.
        XCTAssertEqual(APIClient.map(URLError(.timedOut)) as? CharlesError, .timeout)
        XCTAssertTrue(CharlesError.server(status: 503).isTransientServerError)
        XCTAssertFalse(CharlesError.server(status: 504).isTransientServerError)
        XCTAssertEqual(APIClient.map(URLError(.serverCertificateUntrusted)) as? CharlesError, .badResponse)
    }
}

extension SharedStorage {
    func writeJSONForTests(_ info: SnapshotInfo) throws { try writeJSON(info, to: infoURL) }
}
