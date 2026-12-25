import CharlesCore
import SwiftUI

/// Un cours de l'onglet « Cours ». Contenu embarqué : lisible hors connexion.
/// Règle : chaque affirmation vient d'une des `sources` du cours. Rien d'inventé.
/// Ton : Charle tutoie, phrases courtes, **gras** sur ce qu'il faut retenir (Markdown).
struct Course: Identifiable {
    enum Block {
        /// Le déroulé de l'arnaque, étape par étape.
        case story([String])
        /// Ce qui doit mettre la puce à l'oreille.
        case signs([String])
        case reflexes([String])
        /// Quoi faire quand le mal est fait.
        case rescue([String])
        case note(String)
        case image(URL, caption: String?)
        case video(URL)
    }

    enum Theme: String, CaseIterable, Identifiable {
        case phone = "Au téléphone"
        case messages = "Dans tes messages"
        case outside = "Dans la rue et au courrier"
        case money = "Achats et argent"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .phone: "phone.fill"
            case .messages: "message.fill"
            case .outside: "signpost.right.fill"
            case .money: "eurosign.circle.fill"
            }
        }
    }

    struct Source: Identifiable {
        let title: String
        let url: URL
        var id: URL { url }
        init(_ title: String, _ url: String) { self.title = title; self.url = URL(string: url)! }
    }

    let id: String
    let theme: Theme
    /// Le nom du piège, en deux ou trois mots : l'étiquette de la pochette.
    let trap: String
    let title: String
    /// L'essentiel en 1 à 2 phrases : sur la carte, et dit par Charle en haut du cours.
    let summary: String
    let tint: Color
    let mood: CharleMood
    let minutes: Int
    let scene: CourseScene
    let body: [Block]
    let sources: [Source]
}

extension Course {
    static let all: [Course] = [
        Course(
            id: "voix-clonee", theme: .phone, trap: "Voix clonée",
            title: "« C'est moi, aide-moi vite ! » Et si c'était une IA ?",
            summary: "Une IA peut imiter la voix d'un proche pour te réclamer de l'argent. Ton meilleur réflexe : raccrocher, puis rappeler toi-même.",
            tint: Palette.danger, mood: .alert, minutes: 2, scene: .clonedVoice,
            body: [
                .story([
                    "**On récupère une voix.** Des vidéos publiques ou des messages vocaux suffisent pour la cloner.",
                    "**Le téléphone sonne**, souvent tard le soir. « C'est moi, j'ai besoin d'aide tout de suite. » Tu crois reconnaître la voix.",
                    "**L'urgence monte.** On te parle d'argent ou de codes, parfois en te demandant de garder le secret.",
                ]),
                .note("Le numéro affiché peut être falsifié lui aussi. **Ni la voix ni le numéro ne prouvent qui appelle.**"),
                .signs([
                    "On te met la pression dès les premières secondes.",
                    "On te demande de **n'en parler à personne**.",
                    "On veut des cartes-cadeaux, des cryptomonnaies ou un code reçu par SMS.",
                    "L'intonation est étrange, avec de longues pauses.",
                ]),
                .reflexes([
                    "**Raccroche, puis rappelle** ton proche sur le numéro enregistré dans tes contacts.",
                    "**Choisissez un mot de passe en famille**, ou une question dont vous seuls avez la réponse. Ne le partagez jamais en public.",
                    "**Ne donne jamais un code reçu par SMS** au téléphone.",
                ]),
                .rescue([
                    "Préviens ta banque sans attendre.",
                    "Garde les preuves : l'heure, le numéro, des captures d'écran.",
                ]),
            ],
            sources: [
                Source("Swisscom : fraude à la voix synthétique au téléphone",
                       "https://www.swisscom.ch/fr/clients-prives/blog/securite/fraude-a-la-voix-synthetique-au-telephone-voici-comment-vous-proteger/"),
            ]),
        Course(
            id: "faux-coursier", theme: .phone, trap: "Faux banquier",
            title: "« Un coursier passe prendre votre carte »",
            summary: "Un faux conseiller t'annonce un problème, puis envoie quelqu'un chercher ta carte. En dehors de ton agence, elle ne se remet à personne.",
            tint: Palette.danger, mood: .protecting, minutes: 2, scene: .courier,
            body: [
                .story([
                    "**Ta « banque » te contacte** par appel, SMS ou e-mail. Parfois, c'est même son vrai numéro qui s'affiche.",
                    "**On t'inquiète** avec des mouvements inhabituels sur ton compte, et on cherche à obtenir ton code.",
                    "**Un « coursier » vient chercher ta carte.** Il retire ensuite le maximum au distributeur, ou paie avec.",
                ]),
                .reflexes([
                    "**Garde ta carte.** Hors de ton agence, tu ne la remets à personne.",
                    "**Raccroche, puis contacte ton conseiller** depuis ton espace bancaire ou en composant toi-même le numéro. N'utilise pas la touche « rappeler ».",
                    "**Ne valide rien dans ton appli** « pour déjouer une arnaque ».",
                ]),
                .note("Une banque ne te demande **jamais** tes informations confidentielles par téléphone ou par e-mail."),
                .rescue([
                    "Fais opposition à ta carte.",
                    "Contacte ta banque et demande un retour de fonds. Il n'est pas garanti, mais il se demande.",
                    "Porte plainte.",
                ]),
            ],
            sources: [
                Source("Crédit Mutuel : alerte faux banquier – faux coursier",
                       "https://www.creditmutuel.fr/fr/particuliers/comptes/alerte-fraude-faux-banquiers-faux-coursier.html"),
            ]),
        Course(
            id: "appels-robots", theme: .phone, trap: "Appel piégé",
            title: "Ça sonne une fois, puis plus rien",
            summary: "Beaucoup d'appels indésirables sont automatisés, et certains veulent juste que tu rappelles. Laisse sonner, et signale-les au 33700.",
            tint: Palette.neutral, mood: .sleeping, minutes: 2, scene: .missedCall,
            body: [
                .story([
                    "**Une ou deux sonneries, et ça coupe.** C'est le « ping call » : si tu rappelles, tu peux tomber sur un numéro surtaxé, ou international et hors forfait.",
                    "**Un message enregistré**, parfois inquiétant, te pousse à rappeler un numéro surtaxé, souvent en 089.",
                    "**Tu décroches, personne ne parle.** Le logiciel a appelé trop de monde à la fois : aucun conseiller n'est libre.",
                ]),
                .reflexes([
                    "**Ne rappelle pas** un numéro inconnu qui n'a sonné qu'une fois.",
                    "**Signale-le au 33700.** C'est gratuit.",
                    "**Bloque le numéro**, ou installe une appli de filtrage. L'Arcep cite celles de Google, Samsung, Truecaller et Orange.",
                ]),
                .note("Depuis le 11 août 2026, une entreprise doit avoir **ton accord avant** de te démarcher par téléphone. Bloctel, lui, s'est arrêté."),
            ],
            sources: [
                Source("Arcep : SMS, appels et courriels indésirables ou frauduleux",
                       "https://www.arcep.fr/demarches-et-services/utilisateurs/sms-appels-et-courriers-electroniques-indesirables-et-ou-frauduleux.html"),
                Source("DGCCRF : règles du démarchage téléphonique",
                       "https://www.economie.gouv.fr/dgccrf/les-fiches-pratiques/les-regles-du-demarchage-telephonique-simposant-aux-entreprises"),
                Source("Selectra : appel silencieux, personne ne parle",
                       "https://selectra.info/telecom/actualites/marche/appel-silencieux-personne-ne-parle"),
            ]),
        Course(
            id: "faux-colis", theme: .messages, trap: "Faux SMS",
            title: "« Votre colis est bloqué »",
            summary: "Un SMS te demande de payer pour débloquer un colis ? C'est un piège : un livreur ne réclame jamais d'argent par SMS ni par e-mail.",
            tint: Palette.warning, mood: .protecting, minutes: 2, scene: .parcelText,
            body: [
                .story([
                    "**Un SMS t'annonce un souci de livraison**, avec un lien à ouvrir.",
                    "**Le lien mène à un faux site** qui ressemble à celui du transporteur.",
                    "**Tu paies, et ta carte est copiée.** Tes informations servent souvent ensuite à un faux conseiller bancaire, dans les heures ou les jours qui suivent.",
                ]),
                .reflexes([
                    "**N'ouvre pas le lien**, et n'installe aucune appli reçue par SMS.",
                    "**Vérifie le vrai suivi** de ton colis, ou contacte le transporteur.",
                    "**Transfère le SMS au 33700.** C'est gratuit. Garde-le ensuite comme preuve.",
                ]),
                .rescue([
                    "Tu as donné ta carte ? Fais opposition tout de suite.",
                    "Méfie-toi si ta « banque » t'appelle dans les jours qui suivent.",
                ]),
            ],
            sources: [
                Source("Cybermalveillance.gouv.fr : hameçonnage à la livraison de colis",
                       "https://www.cybermalveillance.gouv.fr/tous-nos-contenus/actualites/escroqueries-livraison-colis"),
                Source("economie.gouv.fr : smishing et faux SMS de livraison",
                       "https://www.economie.gouv.fr/particuliers/numerique-et-cybersecurite/smishing-comment-reagir-face-aux-sms-frauduleux-de-livraison-de-colis"),
            ]),
        Course(
            id: "faux-organismes", theme: .messages, trap: "Faux remboursement",
            title: "Impôts, Ameli, CPF : le faux cadeau",
            summary: "On te promet un remboursement, à condition de donner ta carte. Les vrais remboursements ne la demandent jamais.",
            tint: Palette.accent, mood: .thinking, minutes: 2, scene: .refund,
            body: [
                .story([
                    "**Un message officiel, en apparence**, t'annonce un remboursement ou une démarche à faire.",
                    "**Le lien ouvre un faux site** qui te demande tes identifiants ou ta carte.",
                ]),
                .signs([
                    "**Impôts :** on te demande ton numéro de carte. Ce n'est jamais le cas, ni pour payer un impôt, ni pour être remboursé. Un vrai remboursement arrive tout seul, sur le compte déjà connu.",
                    "**Assurance Maladie :** on te demande de « valider » un remboursement. Elle ne le fait jamais.",
                    "**CPF :** le message se dit de France Travail ou de Moncompteformation, deux noms souvent usurpés.",
                ]),
                .reflexes([
                    "**N'ouvre pas le lien.** Tape toi-même l'adresse officielle dans ton navigateur.",
                    "**Regarde dans ton espace personnel** : une vraie démarche y sera affichée.",
                    "**Garde tes identifiants pour toi** après un message ou un appel que tu n'attendais pas.",
                ]),
                .rescue(["Tu as transmis tes données bancaires ? Fais opposition immédiatement."]),
            ],
            sources: [
                Source("Cybermalveillance.gouv.fr : remboursement d'impôt et hameçonnage",
                       "https://www.cybermalveillance.gouv.fr/tous-nos-contenus/actualites/remboursement-impot-hameconnage"),
                Source("Cybermalveillance.gouv.fr : hameçonnage aux couleurs d'Ameli",
                       "https://www.cybermalveillance.gouv.fr/tous-nos-contenus/actualites/hameconnage-assurance-maladie-ameli"),
                Source("impots.gouv.fr : courriels et SMS frauduleux",
                       "https://www.impots.gouv.fr/courriels-et-sms-frauduleux-hameconnage-ou-phishing"),
            ]),
        Course(
            id: "faux-qr-code", theme: .outside, trap: "QR code piégé",
            title: "Un QR code peut en cacher un autre",
            summary: "Sur un parcmètre ou une borne, un autocollant peut recouvrir le vrai QR code. Regarde bien, puis vérifie l'adresse.",
            tint: Palette.neutral, mood: .alert, minutes: 2, scene: .qrSticker,
            body: [
                .story([
                    "**Un autocollant est posé sur le vrai QR code** d'un parcmètre ou d'une borne de recharge.",
                    "**Tu scannes, et un faux site s'ouvre.** Il te demande des informations ou un paiement.",
                    "**Il existe aussi sur papier**, dans de faux avis de contravention ou de passage.",
                ]),
                .reflexes([
                    "**Avant de scanner**, vérifie qu'aucun QR code n'est collé par-dessus un autre.",
                    "**Après le scan, lis l'adresse.** Au moindre doute, n'ouvre pas.",
                    "**Pour ta banque**, utilise l'appli officielle ou tape l'adresse toi-même.",
                ]),
                .note("Un doute sur un lien ? Colle-le dans l'onglet **Vérifier**, je le regarde avec toi."),
                .rescue([
                    "Garde les preuves.",
                    "Contacte ta banque, puis porte plainte.",
                ]),
            ],
            sources: [
                Source("economie.gouv.fr : arnaque au QR code ou quishing",
                       "https://www.economie.gouv.fr/particuliers/numerique-et-cybersecurite/arnaque-au-qr-code-ou-quishing-comment-la-reconnaitre-et-que-faire"),
                Source("Cybermalveillance.gouv.fr : le quishing",
                       "https://www.cybermalveillance.gouv.fr/tous-nos-contenus/actualites/quishing-hameconnage-qr-code"),
            ]),
        Course(
            id: "fausse-carte", theme: .outside, trap: "Identité volée",
            title: "Une carte bancaire que tu n'as jamais demandée",
            summary: "Elle est à ton nom, dans ta boîte aux lettres, et tu n'as rien demandé ? Quelqu'un utilise peut-être ton identité. Ne l'active pas.",
            tint: Palette.warning, mood: .thinking, minutes: 2, scene: .unexpectedCard,
            body: [
                .story([
                    "**Tes données ont pu fuiter**, ou être volées par hameçonnage.",
                    "**Quelqu'un ouvre un compte** ou prend un crédit à ton nom.",
                    "**La carte arrive chez toi**, car l'adresse n'a pas été changée. Le fraudeur peut ensuite chercher à intercepter ton courrier.",
                ]),
                .reflexes([
                    "**N'active pas la carte, et ne la jette pas.** Garde-la avec le courrier : c'est une preuve.",
                    "**Contacte l'organisme** avec le numéro de son site officiel, pas celui du courrier.",
                    "**Dépose une pré-plainte** pour usurpation d'identité.",
                    "**Préviens ta banque** habituelle.",
                ]),
            ],
            sources: [
                Source("Secours.org : carte bancaire reçue à domicile (site privé, à recouper)",
                       "https://secours.org/arnaque-carte-bancaire-recue-domicile"),
            ]),
        Course(
            id: "fausse-annonce", theme: .money, trap: "Fausse annonce",
            title: "Acheter et vendre en ligne, l'esprit tranquille",
            summary: "Un paiement inhabituel, un lien, une discussion qui quitte le site : trois signes qu'il vaut mieux ralentir.",
            tint: Palette.safe, mood: .happy, minutes: 2, scene: .listing,
            body: [
                .signs([
                    "**On veut quitter le site** très vite, surtout pour une messagerie instantanée.",
                    "**On t'envoie un lien de paiement.** Il peut être faux.",
                    "**On te propose un paiement détourné :** PCS, Transcash, Neosurf, Moneygram, mandat cash ou Western Union.",
                ]),
                .reflexes([
                    "**Pour un objet de valeur**, préfère la remise en main propre, dans un lieu public.",
                    "**Tu vends ?** Attends d'avoir reçu l'argent avant d'expédier.",
                    "**On te demande ta pièce d'identité ?** Écris sur la copie le motif, la date et le destinataire.",
                ]),
                .rescue(["Tu peux porter plainte en ligne sur THESEE contre un faux acheteur, même si tu n'as rien versé."]),
            ],
            sources: [
                Source("Cybermalveillance.gouv.fr : 20 conseils pour la vente entre particuliers",
                       "https://www.cybermalveillance.gouv.fr/tous-nos-contenus/bonnes-pratiques/conseils-sites-vente-particuliers"),
                Source("Service-public.fr : plainte pour escroquerie à la petite annonce",
                       "https://www.service-public.gouv.fr/particuliers/vosdroits/F47157/0_1_0_0_0_0_2?idFicheParent=N31138"),
            ]),
        Course(
            id: "faux-investissement", theme: .money, trap: "Argent facile",
            title: "« Rendement garanti » : quand l'amour parle d'argent",
            summary: "Une belle rencontre en ligne, puis un placement miracle ? Aucune société sérieuse ne peut te garantir un rendement.",
            tint: Palette.danger, mood: .protecting, minutes: 2, scene: .romanceInvestment,
            body: [
                .story([
                    "**Une rencontre en ligne.** Sur une appli ou un réseau, quelqu'un gagne ta confiance : une fausse histoire d'amour, ou une fausse amitié.",
                    "**Un placement à essayer.** On te laisse parfois retirer une petite somme, pour te rassurer.",
                    "**Tu investis davantage, et tout se ferme.** La personne disparaît, ou te réclame de fausses taxes.",
                ]),
                .signs([
                    "On te promet un rendement minimum sur des cryptomonnaies.",
                    "**« L'AMF » te contacte** sans que tu aies rien demandé : ce n'est jamais elle.",
                ]),
                .reflexes([
                    "**Cherche la plateforme sur les listes de l'AMF.** Si elle n'est pas sur la liste noire, reste prudent : cette liste n'est pas complète.",
                    "**Méfie-toi des titres officiels.** Les escrocs se font passer pour des professionnels autorisés.",
                ]),
                .rescue([
                    "Porte plainte. L'AMF ne peut pas récupérer ton argent.",
                    "Appelle Épargne Info Service au 01 53 45 62 00 pour être orienté.",
                ]),
            ],
            sources: [
                Source("AMF : crypto-monnaies, attention aux arnaques",
                       "https://www.amf-france.org/sites/institutionnel/files/pdf/59192/fr/%3C%3C_Crypto-monnaies_%3E%3E_(bitcoin,_etc_)__attention_aux_arnaques_!.pdf"),
                Source("Cybermalveillance.gouv.fr : escroquerie au placement financier",
                       "https://www.cybermalveillance.gouv.fr/tous-nos-contenus/fiches-reflexes/escroquerie-placement-financier"),
            ]),
    ]
}
