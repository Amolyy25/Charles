import XCTest
@testable import CharlesCore

final class SnapshotTests: XCTestCase {
    func testBinarySearchFindsAllAndOnlyMembers() throws {
        var rng = SystemRandomNumberGenerator()
        let domains = (0..<5000).map { _ in Hash8(UInt64.random(in: 0...UInt64.max, using: &rng)) }
        let urls = (0..<3000).map { _ in Hash8(UInt64.random(in: 0...UInt64.max, using: &rng)) }
        let snap = try SnapshotFile(data: SnapshotFile.build(version: 42, domains: domains, urls: urls))
        XCTAssertEqual(snap.version, 42)
        for h in domains { XCTAssertTrue(snap.containsDomain(h)) }
        for h in urls { XCTAssertTrue(snap.containsURL(h)) }
        // Les deux tables sont indépendantes.
        XCTAssertFalse(snap.containsURL(domains[0]) && !urls.contains(domains[0]))
        XCTAssertFalse(snap.containsDomain(Hash8(0)) && !domains.contains(Hash8(0)))
    }

    func testBoundariesAndEmptyTables() throws {
        let lo = Hash8(0), hi = Hash8(UInt64.max), mid = Hash8(1 << 63)
        let snap = try SnapshotFile(data: SnapshotFile.build(version: 1, domains: [hi, lo, mid], urls: []))
        XCTAssertTrue(snap.containsDomain(lo)); XCTAssertTrue(snap.containsDomain(hi)); XCTAssertTrue(snap.containsDomain(mid))
        XCTAssertFalse(snap.containsDomain(Hash8(2)))
        XCTAssertFalse(snap.containsURL(lo))
        let empty = try SnapshotFile(data: SnapshotFile.build(version: 1, domains: [], urls: []))
        XCTAssertFalse(empty.containsDomain(lo))
    }

    func testRejectsCorruptFiles() {
        var good = SnapshotFile.build(version: 1, domains: [Hash8(5)], urls: [])
        XCTAssertThrowsError(try SnapshotFile(data: good.dropLast()))
        XCTAssertThrowsError(try SnapshotFile(data: Data("LNKSF2".utf8) + good.dropFirst(6)))
        XCTAssertThrowsError(try SnapshotFile(data: Data()))
        good.append(0)
        XCTAssertThrowsError(try SnapshotFile(data: good))
    }

    func testMatchesBackendFormatByteForByte() {
        // version=1, 1 domaine = 0x0102030405060708, 0 URL.
        let data = SnapshotFile.build(version: 1, domains: [Hash8(0x0102030405060708)], urls: [])
        XCTAssertEqual(Array(data), Array("LNKSF1".utf8) + [0,0,0,1, 0,0,0,1, 0,0,0,0, 1,2,3,4,5,6,7,8])
    }

    func testMappedFileLookup() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("snap-\(UUID()).bin")
        defer { try? FileManager.default.removeItem(at: url) }
        let h = Normalizer.hash8(of: "evil.example")
        try SnapshotFile.build(version: 7, domains: [h], urls: []).write(to: url)
        XCTAssertTrue(try SnapshotFile(url: url).containsDomain(h))
    }
}
