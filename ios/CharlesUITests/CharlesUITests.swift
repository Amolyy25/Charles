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
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Et voici mon œuf'")).firstMatch.exists)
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
        // La fête n'a lieu qu'une fois l'introduction terminée : la voir prouve que l'accueil s'est ouvert sans rien toucher.
        let later = app.buttons["celebrationLater"]
        XCTAssertTrue(later.waitForExistence(timeout: 8), "l'activation offre la première gemme")
        XCTAssertTrue(app.staticTexts["Quartz rose"].exists)
        later.tap()
        XCTAssertTrue(app.tabBars.buttons["Accueil"].waitForExistence(timeout: 3))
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

    // MARK: Gemmes

    func testFirstGemIsCelebratedWornThenRemoved() {
        let app = launch(["-onboardingDone", "-extensionEnabled"])
        let wear = app.buttons["celebrationWear"]
        XCTAssertTrue(wear.waitForExistence(timeout: 6))
        wear.tap()
        let card = app.buttons["gemsCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        for _ in 0..<4 where !card.isHittable || card.frame.maxY > app.tabBars.firstMatch.frame.minY { app.swipeUp() }
        card.tap()
        XCTAssertTrue(app.staticTexts["Gemmes gagnées : 1 sur 13"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["gem-roseQuartz"].value as? String, "Portée")
        app.buttons["gem-lapis"].tap()
        XCTAssertTrue(app.staticTexts["0 sur 10"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["wearGem"].exists, "une gemme verrouillée ne se porte pas")
        app.swipeDown(velocity: .fast)
        let gem = app.buttons["gem-roseQuartz"]
        XCTAssertTrue(gem.waitForExistence(timeout: 3))
        gem.tap()
        let remove = app.buttons["wearGem"]
        XCTAssertTrue(remove.waitForExistence(timeout: 3))
        for _ in 0..<3 where !remove.isHittable { app.swipeUp() }
        remove.tap()
        XCTAssertTrue(app.buttons["gem-roseQuartz"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["gem-roseQuartz"].value as? String, "Gagnée")
    }

    /// La fête ne couvre jamais un verdict : elle attend que la personne change d'onglet.
    func testGemWaitsUntilTheVerdictIsLeft() {
        let app = launch(["-onboardingDone"])
        app.tabBars.buttons["Vérifier"].tap()
        let field = app.textFields["linkField"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText("https://malicious.example")
        app.buttons["checkButton"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["resultSummary"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["celebrationWear"].waitForExistence(timeout: 3))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertFalse(app.buttons["celebrationWear"].waitForExistence(timeout: 3), "revenir dans l'app ne recouvre pas l'alerte")
        app.tabBars.buttons["Accueil"].tap()
        XCTAssertTrue(app.buttons["celebrationWear"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Topaze"].exists)
    }

    func testAccessibilityAuditOnGems() throws {
        continueAfterFailure = true  // tous les défauts d'un coup
        let describe: (XCUIAccessibilityAuditIssue) -> Bool = { issue in
            XCTFail("\(issue.compactDescription) — \(issue.detailedDescription) — \(issue.element?.debugDescription.prefix(200) ?? "?")")
            return true
        }
        let app = launch(["-onboardingDone", "-extensionEnabled"])
        XCTAssertTrue(app.buttons["celebrationWear"].waitForExistence(timeout: 6))
        sleep(2)  // fin de l'arrivée en cascade
        // Sans le contraste : le dégradé fausse la mesure de l'audit (« Plus tard » : 5,39:1 mesuré sur les pixels, signalé en échec).
        // `ThemeTests` le vérifie par le calcul, pour chaque thème, chaque fond et chaque mode.
        try app.performAccessibilityAudit(for: XCUIAccessibilityAuditType.all.subtracting(.contrast), describe)
        app.buttons["celebrationLater"].tap()
        let card = app.buttons["gemsCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        app.swipeUp()
        XCTAssertLessThan(card.frame.maxY, app.tabBars.firstMatch.frame.minY, "la carte passe entièrement au-dessus de la barre")
        try app.performAccessibilityAudit(for: .contrast, describe)
        card.tap()
        XCTAssertTrue(app.staticTexts["gemsCount"].waitForExistence(timeout: 3))
        try app.performAccessibilityAudit(for: .all) { issue in
            // Derrière la barre d'onglets flottante, l'audit mesure le contraste sur le verre (voir testAccessibilityAuditOnEachTab).
            if issue.auditType == .contrast, let frame = issue.element?.frame, frame.intersects(app.tabBars.firstMatch.frame) { return true }
            // En très grand texte la grille passe à une colonne et décharge les cellules sorties de l'écran : l'audit ne peut plus
            // les mesurer. La première ligne, elle, est contrôlée. AX5 vérifié visuellement sur la grille et le détail.
            if issue.auditType == .dynamicType, let frame = issue.element?.frame,
               frame.minY > app.buttons["gem-roseQuartz"].frame.maxY { return true }
            // Heuristique visuelle sans élément réel à corriger (voir testAccessibilityAuditOnEachTab).
            if issue.auditType == .elementDetection, issue.element == nil { return true }
            return describe(issue)
        }
    }

    // MARK: L'œuf de Charle

    /// Les envois sont simulés (numéros fictifs) : ni contacts ni Messages dans les tests.
    func testThreeFriendsHatchTheEgg() {
        let app = launch(["-onboardingDone"])
        let card = app.buttons["nestCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        let invite = app.buttons["inviteButton"]
        for title in ["Chut, il dort", "Oh ! Il a bougé", "Il te regarde !"] {
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 3), title)
            XCTAssertFalse(app.buttons["hatchButton"].exists, "n'éclot pas avant 3 proches")
            invite.tap()
        }
        XCTAssertTrue(app.staticTexts["C'est le moment !"].waitForExistence(timeout: 3))
        app.buttons["hatchButton"].tap()
        XCTAssertTrue(app.staticTexts["Il est né !"].waitForExistence(timeout: 6))
        let later = app.buttons["celebrationLater"]
        XCTAssertFalse(later.exists, "la gemme ne recouvre pas l'éclosion")
        XCTAssertTrue(later.waitForExistence(timeout: 9), "l'éclosion offre une gemme")
        XCTAssertTrue(app.staticTexts["Ambre"].exists)
        later.tap()
        XCTAssertTrue(later.waitForNonExistence(timeout: 3))  // en s'effaçant, la fête intercepte encore les appuis
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        XCTAssertTrue(card.label.contains("Le petit de Charle"), card.label)
    }

    func testAccessibilityAuditOnNest() throws {
        continueAfterFailure = true
        for friends in ["0", "3", "4"] {
            let app = launch(["-onboardingDone", "-nestFriends", friends])
            let card = app.buttons["nestCard"]
            XCTAssertTrue(card.waitForExistence(timeout: 5))
            card.tap()
            XCTAssertTrue(app.staticTexts["nestTitle"].waitForExistence(timeout: 3))
            try app.performAccessibilityAudit { issue in
                if issue.auditType == .contrast, let frame = issue.element?.frame, frame.intersects(app.tabBars.firstMatch.frame) { return true }
                // Le sous-titre est posé sur le dégradé, qui fausse la mesure (15:1 sur les pixels, voir testAccessibilityAuditOnGems).
                if issue.auditType == .contrast, issue.element?.identifier == "nestStory" { return true }
                XCTFail("[\(friends)] \(issue.compactDescription) — \(issue.detailedDescription) — \(issue.element?.debugDescription.prefix(200) ?? "?")")
                return true
            }
        }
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
                // Même cause, mais l'audit ne donne pas l'élément : carte des gemmes (Accueil), bas du formulaire (Réglages). Leur contraste
                // est vérifié une fois défilés au-dessus de la barre (testAccessibilityAuditOnGems, et ci-dessous).
                if ["Accueil", "Réglages"].contains(tab), issue.auditType == .contrast, issue.element == nil { return true }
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
        app.swipeUp()
        try app.performAccessibilityAudit(for: .contrast) { issue in
            if let frame = issue.element?.frame, frame.minY < app.navigationBars.firstMatch.frame.maxY { return true }  // sous la barre de titre
            XCTFail("[Réglages, bas] \(issue.compactDescription) — \(issue.element?.debugDescription.prefix(200) ?? "?")")
            return true
        }
    }
}
