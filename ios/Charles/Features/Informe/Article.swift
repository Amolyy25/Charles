import SwiftUI

/// Un article de « Je m'informe ». Contenu embarqué : lisible hors connexion.
/// Règle : chaque affirmation vient d'une des `sources` de l'article. Rien d'inventé.
/// Pour illustrer un article, renseigner `cover` ou ajouter des blocs `.image` / `.video` (URL https).
struct Article: Identifiable {
    enum Block {
        case heading(String)
        case paragraph(String)
        case tips([String])
        case image(URL, caption: String?)
        case video(URL)
    }

    struct Source: Identifiable {
        let title: String
        let url: URL
        var id: URL { url }
        init(_ title: String, _ url: String) { self.title = title; self.url = URL(string: url)! }
    }

    let id: String
    let title: String
    /// « En bref » : 1 à 2 phrases, affiché en haut de la page et sur la carte.
    let summary: String
    let symbol: String
    let tint: Color
    let minutes: Int
    var cover: URL?
    let body: [Block]
    let sources: [Source]
}

extension Article {
    static let all: [Article] = [
        Article(
            id: "voix-clonee",
            title: "Votre voix clonée par une IA",
            summary: "Des escrocs imitent la voix d'un proche avec une IA pour réclamer de l'argent en urgence. Au moindre doute, raccrochez et rappelez.",
            symbol: "waveform.badge.mic", tint: Palette.danger, minutes: 2,
            body: [
                .heading("Comment ça marche"),
                .paragraph("Selon Swisscom, des enregistrements publics (vidéos, messages vocaux…) suffisent à cloner une voix. L'appel arrive souvent tard le soir : « C'est moi, j'ai besoin d'aide tout de suite. » La voix paraît familière, l'histoire ressemble à une urgence, puis on parle d'argent ou de codes, parfois en demandant de garder le secret."),
                .paragraph("Le numéro affiché peut lui aussi être falsifié : ni la voix ni le numéro ne prouvent qui appelle."),
                .heading("Les signaux d'alerte"),
                .tips([
                    "Une urgence et une forte pression dès le début de l'appel.",
                    "On vous demande de n'en parler à personne.",
                    "Paiement en cartes-cadeaux ou en cryptomonnaies, ou demande de codes reçus par SMS.",
                    "Une intonation étrange ou de longues pauses.",
                ]),
                .heading("Comment réagir"),
                .tips([
                    "Raccrochez, puis rappelez la personne sur le numéro enregistré dans vos contacts.",
                    "Convenez avec vos proches d'un mot de passe ou d'une question de contrôle que seuls eux connaissent, sans le partager en public.",
                    "Ne donnez jamais par téléphone un code reçu par SMS.",
                    "Si vous avez payé : prévenez votre banque sans attendre et gardez les preuves (heure, numéro, captures).",
                ]),
            ],
            sources: [
                Source("Swisscom : fraude à la voix synthétique au téléphone",
                       "https://www.swisscom.ch/fr/clients-prives/blog/securite/fraude-a-la-voix-synthetique-au-telephone-voici-comment-vous-proteger/"),
            ]),
        Article(
            id: "faux-coursier",
            title: "Le faux banquier et son coursier",
            summary: "Un faux conseiller vous dit que votre carte est compromise et envoie un « coursier » la récupérer. Votre carte ne doit être remise à personne.",
            symbol: "phone.fill.arrow.down.left", tint: Palette.danger, minutes: 2,
            body: [
                .heading("Comment ça marche"),
                .paragraph("Selon le Crédit Mutuel, vous recevez un appel, un SMS ou un e-mail de quelqu'un qui se fait passer pour votre banquier, parfois avec le vrai numéro de la banque affiché (usurpation). Il parle de mouvements inhabituels, puis explique qu'un coursier va passer récupérer votre carte."),
                .paragraph("Le but : obtenir votre code et la carte. Le faux coursier retire ensuite le maximum au distributeur ou paie avec."),
                .heading("Les bons réflexes"),
                .tips([
                    "En dehors de votre agence, votre carte ne doit être remise à personne.",
                    "Une banque ne demande jamais vos informations confidentielles par téléphone ou e-mail.",
                    "On vous appelle ? Raccrochez et contactez votre conseiller par un canal sûr : votre espace bancaire en ligne ou un numéro que vous composez vous-même, sans la touche « rappeler ».",
                    "Ne validez jamais une opération sur votre appli « pour déjouer une arnaque ».",
                ]),
                .heading("Si c'est arrivé"),
                .paragraph("Faites opposition à la carte, contactez votre banque, demandez un retour de fonds (sans garantie) et portez plainte."),
            ],
            sources: [
                Source("Crédit Mutuel : alerte faux banquier – faux coursier",
                       "https://www.creditmutuel.fr/fr/particuliers/comptes/alerte-fraude-faux-banquiers-faux-coursier.html"),
            ]),
        Article(
            id: "fausse-carte",
            title: "La carte bancaire reçue sans l'avoir demandée",
            summary: "Une carte arrive dans votre boîte aux lettres alors que vous n'avez rien demandé : cela peut signaler une usurpation de votre identité.",
            symbol: "creditcard.trianglebadge.exclamationmark.fill", tint: Palette.warning, minutes: 2,
            body: [
                .heading("Ce que ça peut cacher"),
                .paragraph("D'après Secours.org, un fraudeur a pu utiliser vos données (issues d'une fuite, d'un hameçonnage…) pour ouvrir un compte ou souscrire un crédit en votre nom. La carte part à votre vraie adresse parce qu'il ne l'a pas changée. Il peut ensuite chercher à intercepter votre courrier."),
                .heading("Que faire"),
                .tips([
                    "N'activez pas la carte, et ne la jetez pas : gardez-la avec le courrier, comme preuve.",
                    "Contactez l'organisme émetteur avec le numéro de son site officiel, pas celui du courrier.",
                    "Déposez une pré-plainte pour usurpation d'identité.",
                    "Prévenez votre banque habituelle.",
                ]),
            ],
            sources: [
                Source("Secours.org : carte bancaire reçue à domicile (site privé, à recouper)",
                       "https://secours.org/arnaque-carte-bancaire-recue-domicile"),
            ]),
        Article(
            id: "appels-robots",
            title: "Appels robots, silences et rappels piégés",
            summary: "Beaucoup d'appels indésirables sont automatisés. Ne rappelez pas un numéro inconnu et signalez-le au 33700.",
            symbol: "phone.badge.waveform.fill", tint: Palette.neutral, minutes: 2,
            body: [
                .heading("Les trois cas courants"),
                .paragraph("Le spam vocal : un message préenregistré, parfois anxiogène, qui vous pousse à rappeler un numéro surtaxé (souvent en 089), selon l'Arcep."),
                .paragraph("Le « ping call » : un appel d'une ou deux sonneries, sans vous laisser le temps de décrocher, pour vous faire rappeler. Le rappel mène à un message qui vous renvoie vers un numéro surtaxé, ou à un numéro international non inclus dans votre forfait (Arcep)."),
                .paragraph("Le silence au décroché : selon Selectra, cela arrive quand plus de personnes décrochent que prévu par le logiciel d'appel, et qu'aucun conseiller n'est libre."),
                .heading("Que faire"),
                .tips([
                    "Ne rappelez pas un numéro inconnu qui n'a sonné qu'une fois.",
                    "Signalez SMS et appels au 33700 (gratuit, selon l'Arcep).",
                    "Bloquez le numéro, ou installez une appli de filtrage d'appels (l'Arcep cite celles de Google, Samsung, Truecaller, Orange).",
                ]),
                .heading("Et le démarchage commercial ?"),
                .paragraph("Depuis le 11 août 2026, il faut votre consentement préalable pour être démarché par téléphone, et Bloctel a cessé son activité (DGCCRF)."),
            ],
            sources: [
                Source("Arcep : SMS, appels et courriels indésirables ou frauduleux",
                       "https://www.arcep.fr/demarches-et-services/utilisateurs/sms-appels-et-courriers-electroniques-indesirables-et-ou-frauduleux.html"),
                Source("DGCCRF : règles du démarchage téléphonique",
                       "https://www.economie.gouv.fr/dgccrf/les-fiches-pratiques/les-regles-du-demarchage-telephonique-simposant-aux-entreprises"),
                Source("Selectra : appel silencieux, personne ne parle",
                       "https://selectra.info/telecom/actualites/marche/appel-silencieux-personne-ne-parle"),
            ]),
        Article(
            id: "faux-colis",
            title: "Le faux SMS de livraison",
            summary: "Un SMS prétend qu'un colis est bloqué et réclame un paiement. Un livreur ne demande jamais d'argent par SMS.",
            symbol: "shippingbox.fill", tint: Palette.warning, minutes: 2,
            body: [
                .heading("Comment ça marche"),
                .paragraph("Le SMS vous renvoie vers un faux site de transporteur pour récupérer vos données bancaires. Selon Cybermalveillance.gouv.fr, les entreprises de livraison ne réclament jamais de paiement par SMS ou par mail."),
                .heading("Que faire"),
                .tips([
                    "Ne cliquez pas, et ne téléchargez aucune appli depuis un lien reçu par SMS.",
                    "Vérifiez le suivi réel de votre colis, ou contactez le transporteur.",
                    "Transférez le SMS au 33700 (gratuit), puis gardez-le comme preuve.",
                    "Si vous avez donné votre carte : faites opposition tout de suite.",
                ]),
                .paragraph("Attention à la suite : les informations volées servent souvent à une fraude au faux conseiller bancaire dans les heures ou les jours qui suivent."),
            ],
            sources: [
                Source("Cybermalveillance.gouv.fr : hameçonnage à la livraison de colis",
                       "https://www.cybermalveillance.gouv.fr/tous-nos-contenus/actualites/escroqueries-livraison-colis"),
                Source("economie.gouv.fr : smishing et faux SMS de livraison",
                       "https://www.economie.gouv.fr/particuliers/numerique-et-cybersecurite/smishing-comment-reagir-face-aux-sms-frauduleux-de-livraison-de-colis"),
            ]),
        Article(
            id: "faux-organismes",
            title: "Faux impôts, Ameli, CPF…",
            summary: "Un message promet un remboursement et vous envoie sur un faux site. Les vrais remboursements n'exigent jamais votre carte.",
            symbol: "building.columns.fill", tint: Palette.accent, minutes: 2,
            body: [
                .heading("Ce que disent les organismes"),
                .tips([
                    "Impôts : le numéro de carte bancaire n'est jamais demandé pour payer un impôt ou recevoir un remboursement, qui arrive automatiquement sur le compte connu de l'administration.",
                    "Assurance Maladie : elle ne demande jamais de valider un remboursement.",
                    "CPF : les escroqueries usurpent souvent France Travail ou Moncompteformation.gouv.fr.",
                ]),
                .heading("Les bons réflexes"),
                .tips([
                    "Ne cliquez pas : tapez vous-même l'adresse officielle dans votre navigateur.",
                    "Ne donnez jamais identifiants ou coordonnées bancaires après un message ou un appel que vous n'avez pas sollicité.",
                    "Si une démarche est vraiment nécessaire, vous la verrez dans votre espace personnel.",
                    "Données bancaires déjà transmises : faites opposition immédiatement.",
                ]),
            ],
            sources: [
                Source("Cybermalveillance.gouv.fr : remboursement d'impôt et hameçonnage",
                       "https://www.cybermalveillance.gouv.fr/tous-nos-contenus/actualites/remboursement-impot-hameconnage"),
                Source("Cybermalveillance.gouv.fr : hameçonnage aux couleurs d'Ameli",
                       "https://www.cybermalveillance.gouv.fr/tous-nos-contenus/actualites/hameconnage-assurance-maladie-ameli"),
                Source("impots.gouv.fr : courriels et SMS frauduleux",
                       "https://www.impots.gouv.fr/courriels-et-sms-frauduleux-hameconnage-ou-phishing"),
            ]),
        Article(
            id: "fausse-annonce",
            title: "Fausses annonces et faux acheteurs",
            summary: "Sur les sites de petites annonces, méfiez-vous des paiements « alternatifs », des liens de paiement et des conversations hors de la plateforme.",
            symbol: "cart.fill", tint: Palette.safe, minutes: 2,
            body: [
                .heading("Les pièges signalés"),
                .tips([
                    "Les moyens de paiement détournés : PCS, Transcash, Neosurf, Moneygram, mandat cash, Western Union.",
                    "Les faux liens de paiement.",
                    "Les invitations trop rapides à poursuivre l'échange hors de la plateforme, surtout sur messagerie instantanée.",
                ]),
                .heading("Bien faire"),
                .tips([
                    "Privilégiez la remise en main propre, dans un lieu public, pour les biens de valeur.",
                    "Vendeur : attendez d'avoir reçu l'argent avant d'expédier.",
                    "Ne donnez pas une copie de pièce d'identité sans la marquer (motif, date, destinataire).",
                    "Victime d'un faux acheteur : vous pouvez porter plainte en ligne sur THESEE, même sans versement.",
                ]),
            ],
            sources: [
                Source("Cybermalveillance.gouv.fr : 20 conseils pour la vente entre particuliers",
                       "https://www.cybermalveillance.gouv.fr/tous-nos-contenus/bonnes-pratiques/conseils-sites-vente-particuliers"),
                Source("Service-public.fr : plainte pour escroquerie à la petite annonce",
                       "https://www.service-public.gouv.fr/particuliers/vosdroits/F47157/0_1_0_0_0_0_2?idFicheParent=N31138"),
            ]),
        Article(
            id: "faux-investissement",
            title: "Investissements miracles et arnaque sentimentale",
            summary: "Aucune société sérieuse ne peut garantir un rendement. Méfiez-vous d'un inconnu qui vous met en confiance puis vous pousse à investir.",
            symbol: "heart.text.square.fill", tint: Palette.danger, minutes: 2,
            body: [
                .heading("Comment ça marche"),
                .paragraph("L'AMF décrit des escrocs qui instaurent la confiance par de fausses relations amoureuses sur des applis de rencontre, ou de fausses amitiés sur les réseaux. Un premier petit retrait est parfois accordé pour vous rassurer, vous investissez davantage, puis ils deviennent injoignables ou réclament de fausses taxes."),
                .heading("Les bons réflexes"),
                .tips([
                    "Aucune société sérieuse ne garantit un rendement minimum sur les crypto-actifs.",
                    "Les escrocs se font passer pour des professionnels autorisés, y compris pour l'AMF elle-même : un contact non sollicité ne vient jamais de l'AMF.",
                    "Vérifiez la plateforme sur les listes de l'AMF (la liste noire n'est pas exhaustive).",
                    "Victime : portez plainte. L'AMF ne peut pas récupérer les fonds ; Épargne Info Service (01 53 45 62 00) peut vous orienter.",
                ]),
            ],
            sources: [
                Source("AMF : crypto-monnaies, attention aux arnaques",
                       "https://www.amf-france.org/sites/institutionnel/files/pdf/59192/fr/%3C%3C_Crypto-monnaies_%3E%3E_(bitcoin,_etc_)__attention_aux_arnaques_!.pdf"),
                Source("Cybermalveillance.gouv.fr : escroquerie au placement financier",
                       "https://www.cybermalveillance.gouv.fr/tous-nos-contenus/fiches-reflexes/escroquerie-placement-financier"),
            ]),
        Article(
            id: "faux-qr-code",
            title: "Le QR code piégé",
            summary: "Un faux QR code collé sur un parcmètre ou une borne de recharge peut mener à un site frauduleux. Vérifiez l'adresse avant tout.",
            symbol: "qrcode", tint: Palette.neutral, minutes: 2,
            body: [
                .heading("Comment ça marche"),
                .paragraph("D'après economie.gouv.fr, des fraudeurs collent un autocollant avec un faux QR code sur un vrai. On en trouve sur des parcmètres, des bornes de recharge, mais aussi dans de faux avis de contravention ou de passage."),
                .heading("Les bons réflexes"),
                .tips([
                    "Avant de scanner, vérifiez qu'aucun QR code n'a été collé par-dessus un autre.",
                    "Après le scan, contrôlez l'adresse affichée. Au moindre doute, n'ouvrez pas.",
                    "Pour votre banque, tapez vous-même l'adresse ou utilisez l'appli officielle.",
                    "Si vous avez saisi des infos ou payé : gardez les preuves, contactez votre banque, puis portez plainte.",
                ]),
                .paragraph("Astuce : vous pouvez coller le lien dans l'onglet « Vérifier » de Charles."),
            ],
            sources: [
                Source("economie.gouv.fr : arnaque au QR code ou quishing",
                       "https://www.economie.gouv.fr/particuliers/numerique-et-cybersecurite/arnaque-au-qr-code-ou-quishing-comment-la-reconnaitre-et-que-faire"),
                Source("Cybermalveillance.gouv.fr : le quishing",
                       "https://www.cybermalveillance.gouv.fr/tous-nos-contenus/actualites/quishing-hameconnage-qr-code"),
            ]),
    ]
}
