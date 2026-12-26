import XCTest
@testable import CharlesCore

final class NestTests: XCTestCase {
    private let phones = ["06 00 00 00 01", "06 00 00 00 02", "06 00 00 00 03"]  // fictifs

    func testHatchesAfterThreeDifferentFriends() {
        var nest = Nest()
        nest.hatch()
        XCTAssertEqual(nest.stage, .egg(friends: 0), "n'éclot pas avant l'heure")
        for (i, phone) in phones.enumerated() {
            XCTAssertEqual(nest.stage, .egg(friends: i))
            nest.addFriend(phone: phone)
        }
        XCTAssertEqual(nest.stage, .ready)
        nest.hatch()
        XCTAssertEqual(nest.stage, .hatched)
    }

    func testSamePersonCountsOnceHoweverTheNumberIsWritten() {
        var nest = Nest()
        nest.addFriend(phone: "06 00 00 00 01")
        for same in ["0600000001", "+33 6 00 00 00 01", "0033600000001", "(06) 00-00-00-01"] {
            XCTAssertTrue(nest.knows(phone: same), same)
            nest.addFriend(phone: same)
        }
        nest.addFriend(phone: "")
        XCTAssertEqual(nest.friends, 1)
        XCTAssertFalse(nest.knows(phone: phones[1]))
    }

    func testPersistsWithoutKeepingAnyNumber() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = SharedStorage(groupID: "test", overrideDirectory: directory)
        _ = NestLedger(storage: storage).update { nest in phones.forEach { nest.addFriend(phone: $0) } }
        XCTAssertEqual(NestLedger(storage: storage).nest.stage, .ready)
        let saved = try String(contentsOf: storage.nestURL, encoding: .utf8)
        XCTAssertFalse(saved.contains("60000000"), saved)
    }
}
