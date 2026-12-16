import XCTest
@testable import CharlesCore

private final class Clock { var t = Date(timeIntervalSince1970: 1_000_000); func advance(_ s: TimeInterval) { t += s } }

final class DialogueEngineTests: XCTestCase {
    private func engine(_ mode: CharleMode = .normal, clock: Clock = Clock(), seed: UInt64 = 7) -> (DialogueEngine, Clock) {
        var state = seed
        // Petit LCG déterministe : les tests ne dépendent pas du hasard.
        let rnd: (Int) -> Int = { n in state = state &* 6364136223846793005 &+ 1442695040888963407; return Int(state >> 33) % n }
        return (DialogueEngine(mode: mode, cooldown: 25, now: { clock.t }, randomIndex: rnd), clock)
    }

    func testNeverRepeatsSameVariantTwiceInARow() {
        for context in DialogueContext.allCases {
            var (e, clock) = engine()
            var previous: Int?
            for _ in 0..<60 {
                clock.advance(60)
                let line = e.next(for: context)
                XCTAssertNotNil(line, "\(context)")
                XCTAssertNotEqual(line?.variant, previous, "\(context) répète la même variante")
                previous = line?.variant
            }
        }
    }

    func testEveryVariantIsUsedBeforeAnyRepeats() {
        var (e, clock) = engine()
        let n = DialogueContext.safe.variantCount
        var seen = Set<Int>()
        for _ in 0..<n { clock.advance(60); seen.insert(e.next(for: .safe)!.variant) }
        XCTAssertEqual(seen, Set(0..<n))
    }

    func testLineMatchesRequestedContextAndMood() {
        var (e, _) = engine()
        let line = e.next(for: .blocked)!
        XCTAssertEqual(line.context, .blocked)
        XCTAssertEqual(line.mood, .protecting)
        XCTAssertTrue(line.key.hasPrefix("charle.blocked."))
        XCTAssertTrue((1...DialogueContext.blocked.variantCount).contains(Int(line.key.split(separator: ".").last!)!))
    }

    func testCooldownSilencesNormalLinesButNotImportantOnes() {
        var (e, clock) = engine()
        XCTAssertNotNil(e.next(for: .welcome))
        clock.advance(10)
        XCTAssertNil(e.next(for: .safe), "dans le cooldown")
        XCTAssertNotNil(e.next(for: .suspicious), "un danger passe toujours")
        clock.advance(24)
        XCTAssertNil(e.next(for: .safe), "le cooldown repart de la dernière bulle")
        clock.advance(2)
        XCTAssertNotNil(e.next(for: .safe))
    }

    func testTapHasShortAntiBurstDelay() {
        var (e, clock) = engine()
        XCTAssertNotNil(e.next(for: .tap))
        clock.advance(1)
        XCTAssertNil(e.next(for: .tap))
        clock.advance(2)
        XCTAssertNotNil(e.next(for: .tap))
    }

    func testDiscreetModeKeepsOnlyImportantAndDirectLines() {
        var (e, clock) = engine(.discreet)
        XCTAssertNil(e.next(for: .welcome))
        XCTAssertNil(e.next(for: .updateDone))
        XCTAssertNotNil(e.next(for: .blocked))
        clock.advance(1)
        XCTAssertNotNil(e.next(for: .error))
        clock.advance(5)
        XCTAssertNotNil(e.next(for: .tap))
    }

    func testHiddenModeIsSilent() {
        var (e, _) = engine(.hidden)
        for c in DialogueContext.allCases { XCTAssertNil(e.next(for: c)) }
    }

    /// Garde-fou contenu : toutes les clés existent en français, 3 à 5 variantes, 12 mots max, tutoiement.
    func testCatalogHasEveryLineInFrenchWithinRules() throws {
        let ios = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let url = ios.appendingPathComponent("Charles/Localizable.xcstrings")
        guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("catalogue introuvable") }
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        let strings = json["strings"] as! [String: Any]
        for context in DialogueContext.allCases {
            XCTAssertTrue((3...5).contains(context.variantCount), "\(context)")
            for n in 1...context.variantCount {
                let key = "charle.\(context.rawValue).\(n)"
                let entry = strings[key] as? [String: Any]
                let fr = ((entry?["localizations"] as? [String: Any])?["fr"] as? [String: Any])?["stringUnit"] as? [String: Any]
                let text = try XCTUnwrap(fr?["value"] as? String, "clé manquante : \(key)")
                XCTAssertLessThanOrEqual(text.split(separator: " ").count, 12, key)
                XCTAssertFalse(text.lowercased().contains("vous") || text.lowercased().contains("votre"), "tutoiement : \(key)")
            }
        }
    }
}
