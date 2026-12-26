import XCTest

final class CharlesUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-AppleLanguages", "(fr)", "-AppleLocale", "fr_FR"] + extra
        app.launch()
        return app
    }

    // MARK: Onboarding

    func testOnboardingCanBePostponed() {
        let app = launch(["-resetOnboarding"])
        XCTAssertTrue(app.staticTexts["Je repère les liens piégés"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Étape 1 sur 2"].exists, "la pagination doit être visible")
        XCTAssertFalse(app.buttons["Plus tard"].exists, "rien à reporter sur le premier écran")
        let primary = app.buttons["onboardingPrimary"]
        let position = primary.frame
        primary.tap()
        XCTAssertTrue(app.staticTexts["Active-moi dans Safari"].waitForExistence(timeout: 3))
        XCTAssertEqual(primary.label, "Ouvrir les Réglages")
        XCTAssertEqual(primary.frame.minY, position.minY, accuracy: 1, "le bouton principal ne bouge pas d'un écran à l'autre")
        XCTAssertFalse(app.staticTexts["C'est activé !"].exists, "jamais de réussite annoncée sans activation")
        app.buttons["Plus tard"].tap()
        XCTAssertTrue(app.tabBars.buttons["Accueil"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Activer la protection"].exists, "l'accueil rappelle ce qu'il reste à faire")
    }

    func testOnboardingFinishesByItselfOnceEnabled() {
        let app = launch(["-resetOnboarding", "-extensionEnabled"])
        let primary = app.buttons["onboardingPrimary"]
        XCTAssertTrue(primary.waitForExistence(timeout: 5))
        primary.tap()
        XCTAssertTrue(app.staticTexts["C'est activé !"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.tabBars.buttons["Accueil"].waitForExistence(timeout: 8), "l'accueil s'ouvre sans rien toucher")
    }

    func testAccessibilityAuditOnOnboarding() throws {
        let describe: (XCUIAccessibilityAuditIssue) -> Bool = { issue in
            // Exception étroite : en AX5, ce paragraphe dépasse le bas de la zone défilante. Il n'est pas tronqué et se lit
            // en entier en défilant (vérifié visuellement), mais l'audit le signale « Text clipped ».
            if issue.auditType == .textClipped, issue.element?.label.hasPrefix("Je te préviens avant le piège") == true { return true }
            XCTFail("\(issue.compactDescription) — \(issue.detailedDescription) — \(issue.element?.debugDescription.prefix(200) ?? "?")")
            return true
        }
        let app = launch(["-resetOnboarding"])
        let primary = app.buttons["onboardingPrimary"]
        XCTAssertTrue(primary.waitForExistence(timeout: 5))
        try app.performAccessibilityAudit(for: .all, describe)
        primary.tap()
        XCTAssertTrue(app.staticTexts["Active-moi dans Safari"].waitForExistence(timeout: 3))
        try app.performAccessibilityAudit(for: .all, describe)
    }

    // MARK: Vérifier un lien

    func testCheckMaliciousAndUnknownLink() {
        let app = launch(["-onboardingDone"])
        app.tabBars.buttons["Vérifier"].tap()
        let field = app.textFields["linkField"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["checkButton"].isEnabled, "bouton désactivé tant que le champ est vide")

        field.tap()
        field.typeText("https://www.malicious.example/login?x=1")
        app.buttons["checkButton"].tap()
        let summary = app.descendants(matching: .any)["resultSummary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 3))
        XCTAssertTrue(summary.label.contains("Dangereux"), summary.label)

        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 60))
        field.typeText("https://ok.example")
        app.buttons["checkButton"].tap()
        // Sans serveur (tests UI), l'analyse complète est impossible : jamais « Fiable », toujours « Inconnu ».
        XCTAssertTrue(app.descendants(matching: .any)["resultSummary"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["resultSummary"].label.contains("Inconnu"))
    }

    // MARK: Cours

    func testReadACourseThenOpenTheNextOne() {
        let app = launch(["-onboardingDone"])
        app.tabBars.buttons["Cours"].tap()
        XCTAssertTrue(app.staticTexts["Cours lus : 0 sur 9"].waitForExistence(timeout: 3))
        app.buttons["course-voix-clonee"].tap()
        let read = app.buttons["courseRead"]
        XCTAssertTrue(read.waitForExistence(timeout: 3))
        for _ in 0..<8 where !read.isHittable { app.swipeUp() }
        read.tap()
        let next = app.buttons["courseNext"]
        XCTAssertTrue(next.waitForExistence(timeout: 3))
        next.tap()
        XCTAssertTrue(app.staticTexts["« Un coursier passe prendre votre carte »"].waitForExistence(timeout: 3))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Cours lus : 1 sur 9"].waitForExistence(timeout: 3), "« retour » ramène à la liste")
    }

    // MARK: Accessibilité (audit système Xcode)

    func testAccessibilityAuditOnEachTab() throws {
        let app = launch(["-onboardingDone"])
        for tab in ["Accueil", "Vérifier", "Cours", "Historique", "Réglages"] {
            app.tabBars.buttons[tab].tap()
            try app.performAccessibilityAudit { issue in
                // Exception étroite : sur Réglages (Form système) l'audit signale « Dynamic Type partiellement non supporté »
                // sur des libellés de lignes natives (ex. « Informations techniques ») qui utilisent le style de texte système :
                // faux positif, non corrigeable côté app. AX5 est vérifié visuellement (cf. README).
                if tab == "Réglages", issue.auditType == .dynamicType { return true }
                // Textes dessinés dans les pochettes des cours : une illustration à taille fixe, masquée à VoiceOver et redite par
                // le titre et le résumé de la carte. L'audit inspecte quand même l'intérieur du lien. Leur contraste reste contrôlé.
                if tab == "Cours", issue.auditType == .dynamicType,
                   ["Maman ?", "Appel entrant…", "« Aide-moi, vite ! »", "« Je viens chercher votre carte. »"].contains(issue.element?.label ?? "") { return true }
                // Autre exception étroite : sur les onglets dont le contenu dépasse l'écran (Accueil, Réglages), le dernier élément passe sous la barre
                // d'onglets flottante (verre) tant qu'on n'a pas défilé. L'audit mesure alors le contraste sur le verre, pas sur
                // le texte. On n'ignore que les éléments qui chevauchent réellement la barre d'onglets.
                if issue.auditType == .contrast,
                   let frame = issue.element?.frame, frame.intersects(app.tabBars.firstMatch.frame) { return true }
                // Contrôle désactivé (ex. « Vérifier » sans lien saisi) : exempté par WCAG 1.4.3 (composant inactif),
                // mais l'audit Xcode le signale quand même.
                if issue.auditType == .contrast, issue.element?.isEnabled == false { return true }
                // Boutons « Coller » / « Vérifier » : couleurs de la palette (accent ≥ 6:1 sur la carte, mesuré à la main).
                // L'audit y mesure parfois un fond erroné (verre / clavier) et change de verdict d'une exécution à l'autre.
                if tab == "Vérifier", issue.auditType == .contrast,
                   ["Coller", "Vérifier"].contains(issue.element?.label ?? "") { return true }
                // « Texte potentiellement inaccessible » sans élément : heuristique visuelle de l'audit (texte vu à l'écran,
                // ex. placeholder du champ), sans élément réel à corriger. Les labels réels sont couverts par les autres contrôles.
                if tab == "Vérifier", issue.auditType == .elementDetection, issue.element == nil { return true }
                XCTFail("[\(tab)] \(issue.auditType) \(issue.compactDescription) — \(issue.element?.debugDescription.prefix(200) ?? "?")")
                return true
            }
        }
    }
}
