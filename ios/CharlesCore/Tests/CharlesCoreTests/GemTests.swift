import XCTest
@testable import CharlesCore

final class GemTests: XCTestCase {
    private var storage: SharedStorage!

    override func setUp() {
        storage = SharedStorage(groupID: "test", overrideDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("gems-\(UUID())"))
    }
    override func tearDown() { try? FileManager.default.removeItem(at: storage.directory) }

    func testGemUnlocksExactlyAtItsTargetAndSurvivesReload() {
        let ledger = GemLedger(storage: storage)
        XCTAssertEqual(ledger.update { $0.raise(.traps, to: 9) }?.isUnlocked(.lapis), false)
        XCTAssertEqual(ledger.collection.progress(toward: .lapis), 9)
        let day = Date(timeIntervalSince1970: 1_760_000_000)
        ledger.update(at: day) { $0.raise(.traps, to: 10) }
        XCTAssertEqual(ledger.collection.unlockDate(of: .lapis), day)
        ledger.update { $0.raise(.traps, to: 0) }
        XCTAssertEqual(ledger.collection.count(of: .traps), 10, "un compteur ne redescend jamais")
    }

    func testOnlyAnUnlockedGemCanBeWorn() {
        let ledger = GemLedger(storage: storage)
        XCTAssertNil(ledger.update { $0.wear(.topaz) }?.worn)
        ledger.update { $0.add(.checks) }
        XCTAssertEqual(ledger.update { $0.wear(.topaz) }?.worn, .topaz)
        XCTAssertEqual(ledger.update { $0.wear(.diamond) }?.worn, .topaz, "une gemme verrouillée ne remplace pas l'actuelle")
        XCTAssertNil(ledger.update { $0.wear(nil) }?.worn)
    }

    func testProtectedDaysCountOncePerDayAndIgnoreClockRollback() {
        var c = GemCollection()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let noon = Date(timeIntervalSince1970: 1_760_011_200)
        c.markProtected(on: noon, calendar: calendar)
        c.markProtected(on: noon.addingTimeInterval(3600), calendar: calendar)
        XCTAssertEqual(c.count(of: .protectedDays), 1)
        c.markProtected(on: noon.addingTimeInterval(-3 * 86_400), calendar: calendar)
        XCTAssertEqual(c.count(of: .protectedDays), 1)
        c.markProtected(on: noon.addingTimeInterval(5 * 86_400), calendar: calendar)
        XCTAssertEqual(c.count(of: .protectedDays), 2, "des jours manqués ne font rien perdre")
    }

    func testAClockSetAheadDoesNotFreezeTheCounter() {
        var c = GemCollection()
        let today = Date(timeIntervalSince1970: 1_760_011_200)
        c.markProtected(on: today.addingTimeInterval(4 * 365 * 86_400))
        c.markProtected(on: today)
        XCTAssertEqual(c.count(of: .protectedDays), 1, "revenir à la bonne date ne rapporte rien")
        c.markProtected(on: today.addingTimeInterval(86_400))
        XCTAssertEqual(c.count(of: .protectedDays), 2)
    }

    func testTheSameSiteReportedAgainCountsOnce() {
        let ledger = GemLedger(storage: storage)
        for _ in 0..<5 { ledger.update { $0.addReport(ofSite: Normalizer.hash8(of: "a.example")) } }
        XCTAssertEqual(ledger.collection.count(of: .reports), 1)
        ledger.update { $0.addReport(ofSite: Normalizer.hash8(of: "b.example")) }
        XCTAssertEqual(ledger.collection.count(of: .reports), 2)
    }

    func testAFailedSaveIsNotReportedAsAnEmptyCollection() throws {
        let ledger = GemLedger(storage: storage)
        try FileManager.default.removeItem(at: storage.directory)
        XCTAssertNil(ledger.update { $0.add(.checks) })
    }

    func testCelebratedOnceRarestFirst() {
        let ledger = GemLedger(storage: storage)
        ledger.update { $0.raise(.traps, to: 10) }
        XCTAssertEqual(ledger.collection.toCelebrate, [.lapis, .amethyst])
        ledger.update { $0.markCelebrated($0.toCelebrate) }
        XCTAssertTrue(ledger.collection.toCelebrate.isEmpty)
    }

    func testNextIsTheClosestLockedGem() {
        var c = GemCollection()
        XCTAssertEqual(c.next, .roseQuartz)
        c.raise(.traps, to: 8)
        c.unlockReached(at: Date())
        XCTAssertEqual(c.next, .lapis)
        for m in GemMetric.allCases { c.raise(m, to: 1000) }
        c.unlockReached(at: Date())
        XCTAssertNil(c.next)
        XCTAssertEqual(c.unlocked, Gem.allCases)
    }

    func testUnknownGemFromANewerVersionDoesNotLoseTheCollection() throws {
        let json = #"{"counts":{"checks":3},"unlockDates":{"topaz":"2026-01-01T00:00:00Z","futur":"2026-01-01T00:00:00Z"},"celebrated":["futur"],"wornID":"futur"}"#
        try Data(json.utf8).write(to: storage.gemsURL)
        let c = GemLedger(storage: storage).collection
        XCTAssertEqual(c.unlocked, [.topaz])
        XCTAssertNil(c.worn)
        XCTAssertEqual(c.count(of: .checks), 3)
    }

    // MARK: Pièges différents (journal des blocages)

    func testSameTrapCountsOnceAndClearingKeepsOnlyTheNumber() {
        let log = BlockLog(storage: storage)
        log.record(host: "a.example", verdict: .malicious)
        log.record(host: "a.example", verdict: .malicious)
        log.record(host: "b.example", verdict: .suspicious)
        XCTAssertEqual(log.total, 3)
        XCTAssertEqual(log.distinctTraps, 2)
        log.clear()
        XCTAssertEqual(log.total, 0)
        XCTAssertTrue(log.events.isEmpty)
        XCTAssertEqual(log.distinctTraps, 2)
    }

    func testLogWrittenBeforeGemsIsKept() throws {
        let id = UUID().uuidString
        let json = #"{"total":7,"events":[{"id":"\#(id)","date":"2026-01-01T00:00:00Z","host":"a.example","verdict":"malicious"}]}"#
        try Data(json.utf8).write(to: storage.blockLogURL)
        let log = BlockLog(storage: storage)
        XCTAssertEqual(log.distinctTraps, 1)
        log.record(host: "b.example", verdict: .malicious)
        XCTAssertEqual(log.total, 8)
        XCTAssertEqual(log.distinctTraps, 2)
    }
}

final class ThemeTests: XCTestCase {
    /// Chaque texte coloré reste lisible (WCAG AA) sur chaque fond, dans les 4 modes, pour tous les thèmes.
    func testEveryThemeIsReadable() {
        let modes: [(String, KeyPath<Tone, RGB>)] = [("clair", \.light), ("sombre", \.dark), ("clair HC", \.lightHC), ("sombre HC", \.darkHC)]
        let themes = [("original", Theme.original)] + Gem.allCases.map { ($0.rawValue, $0.theme) }
        for (name, theme) in themes {
            let inks = [("accent", theme.accent), ("secondaire", theme.secondaryText), ("sûr", .safe), ("alerte", .warning), ("danger", .danger), ("neutre", .neutral)]
            let papers = [("fond", theme.background), ("lueur", theme.backgroundGlow), ("carte", theme.card)]
            for (mode, key) in modes {
                for (ink, tone) in inks {
                    for (paper, ground) in papers {
                        let ratio = tone[keyPath: key].contrast(with: ground[keyPath: key])
                        XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(name), \(mode) : \(ink) sur \(paper)")
                    }
                }
                XCTAssertGreaterThanOrEqual(Tone.onAccent[keyPath: key].contrast(with: theme.accent[keyPath: key]), 4.5, "\(name), \(mode) : texte de bouton")
            }
        }
    }
}
