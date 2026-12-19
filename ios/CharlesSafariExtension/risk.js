// Charles — flair local : juge une adresse et une page sans rien envoyer nulle part.
// Partagé par background.js (avant d'ouvrir une page), blocked.js (pour expliquer) et escort.js (sur la page).
// Les règles sur les marques reprennent app/analyze/brands.py et lexical.py du serveur, en plus léger.
(() => {
  // Marques souvent imitées → domaines officiels. Un site officiel n'est jamais soupçonné (sauf http).
  const BRANDS = {
    ameli: ["ameli.fr"], impots: ["impots.gouv.fr", "gouv.fr"], antai: ["antai.gouv.fr", "gouv.fr"],
    franceconnect: ["franceconnect.gouv.fr", "gouv.fr"], ants: ["ants.gouv.fr", "gouv.fr"], caf: ["caf.fr"],
    urssaf: ["urssaf.fr"], francetravail: ["francetravail.fr"],
    laposte: ["laposte.fr", "laposte.net", "labanquepostale.fr", "lapostemobile.fr"], colissimo: ["colissimo.fr", "laposte.fr"],
    chronopost: ["chronopost.fr"], mondialrelay: ["mondialrelay.fr", "mondialrelay.com"],
    vinted: ["vinted.fr", "vinted.com"], leboncoin: ["leboncoin.fr"], doctolib: ["doctolib.fr"], edf: ["edf.fr"],
    engie: ["engie.fr", "engie.com"], totalenergies: ["totalenergies.fr", "totalenergies.com"],
    sncf: ["sncf.com", "sncf-connect.com", "sncf.fr"], orange: ["orange.fr", "orange.com"], sfr: ["sfr.fr"],
    bouyguestelecom: ["bouyguestelecom.fr"], freebox: ["free.fr", "freebox.fr"],
    labanquepostale: ["labanquepostale.fr"], creditagricole: ["credit-agricole.fr", "credit-agricole.com", "ca-paris.fr"],
    "credit-agricole": ["credit-agricole.fr", "credit-agricole.com"],
    societegenerale: ["societegenerale.fr", "societegenerale.com"],
    bnpparibas: ["mabanque.bnpparibas", "bnpparibas.com", "bnpparibas.fr"],
    boursorama: ["boursorama.com", "boursobank.com"], boursobank: ["boursobank.com", "boursorama.com"],
    creditmutuel: ["creditmutuel.fr"], "caisse-epargne": ["caisse-epargne.fr"], lcl: ["lcl.fr"],
    revolut: ["revolut.com"], paypal: ["paypal.com", "paypal.fr", "paypal.me", "paypalobjects.com", "paypal-community.com"],
    mastercard: ["mastercard.com", "mastercard.fr"],
    apple: ["apple.com", "icloud.com", "apple.fr"], icloud: ["icloud.com", "apple.com"],
    microsoft: ["microsoft.com", "live.com", "office.com", "microsoftonline.com", "outlook.com"],
    office365: ["office.com", "microsoft.com", "microsoftonline.com"], outlook: ["outlook.com", "live.com", "microsoft.com"],
    google: ["google.com", "google.fr", "google.be", "google.ch", "google.ca", "google.de", "google.co.uk",
      "gmail.com", "youtube.com", "googleusercontent.com", "googleapis.com", "gstatic.com", "withgoogle.com"],
    gmail: ["gmail.com", "google.com"],
    amazon: ["amazon.fr", "amazon.com", "amazon.de", "amazon.co.uk", "amazon.es", "amazon.it", "media-amazon.com"],
    netflix: ["netflix.com"], facebook: ["facebook.com", "fb.com", "meta.com"], instagram: ["instagram.com"],
    whatsapp: ["whatsapp.com", "whatsapp.net"], dhl: ["dhl.com", "dhl.fr", "dhl.de"], fedex: ["fedex.com"],
    ups: ["ups.com"], steam: ["steampowered.com", "steamcommunity.com"], binance: ["binance.com"],
    coinbase: ["coinbase.com"],
  };
  // Trop courts ou trop communs pour être cherchés en morceau de mot (seulement en libellé entier).
  const WHOLE_LABEL_ONLY = new Set(["caf", "ants", "edf", "ups", "lcl", "sfr", "dhl", "orange", "apple", "steam"]);
  // Mots que les faux sites collent à une marque (« paypal-secure », « ameliremboursement », « amazon24 »).
  const AFFIXES = new Set(("login signin secure securite support service services client clients verif verify " +
    "verification account compte comptes update maj help aide info infos online enligne web app connect connexion " +
    "mon my espace assistance rembours remboursement fr france officiel official auth id pay paiement payment suivi " +
    "tracking colis livraison delivery sms mobile portail acces access confirm confirmation alert alerte bank banque " +
    "user users content usercontent cloud mail drive docs store shop").split(" "));

  // Hébergeurs où n'importe qui publie sa page sous un sous-domaine (chaque sous-domaine = un inconnu différent).
  const TENANT_HOSTS = new Set(("github.io gitlab.io blogspot.com blogspot.fr vercel.app netlify.app pages.dev " +
    "workers.dev r2.dev herokuapp.com web.app firebaseapp.com appspot.com onrender.com fly.dev glitch.me repl.co " +
    "replit.app surge.sh ngrok.io ngrok-free.app ngrok.app trycloudflare.com duckdns.org wixsite.com weebly.com " +
    "wordpress.com webflow.io carrd.co godaddysites.com myshopify.com notion.site framer.website framer.app " +
    "typedream.app 000webhostapp.com infinityfreeapp.com rf.gd epizy.com azurewebsites.net blob.core.windows.net " +
    "cloudfront.net s3.amazonaws.com googleusercontent.com storage.googleapis.com firebasestorage.googleapis.com " +
    "web.core.windows.net azureedge.net supabase.co aliyuncs.com myqcloud.com square.site site123.me jimdosite.com " +
    "mystrikingly.com webnode.page webnode.fr ipfs.dweb.link translate.goog").split(" "));
  // Pages publiées par n'importe qui sous l'adresse d'un grand site (le danger est dans le chemin).
  const PATH_HOSTS = new Set(("sites.google.com docs.google.com drive.google.com forms.gle script.google.com " +
    "dropbox.com dl.dropboxusercontent.com 1drv.ms onedrive.live.com sharepoint.com ipfs.io github.com " +
    "pastebin.com mediafire.com mega.nz forms.office.com jotform.com typeform.com").split(" "));
  // Suffixes publics à deux niveaux les plus courants (pas de liste complète embarquée).
  const MULTI_SUFFIXES = new Set(("co.uk org.uk me.uk ac.uk gov.uk com.au net.au org.au co.nz co.jp ne.jp com.br " +
    "com.mx com.ar com.tr com.cn com.hk com.sg com.my co.za co.in co.kr co.il com.ua com.pl gouv.fr asso.fr com.fr " +
    "nom.fr tm.fr co.ma gov.ma com.tn com.dz").split(" "));
  const RISKY_TLDS = new Set(("zip mov xyz top click loan work gq tk ml cf ga icu cyou rest buzz cfd sbs monster lol " +
    "quest bond vip win bid country stream download racing review kim men date party trade accountant science " +
    "cricket faith webcam pw su shop online site live").split(" "));
  const BAIT = ["login", "signin", "verify", "verif", "secure", "account", "compte", "update", "confirm", "banking",
    "password", "unlock", "debloq", "suspend", "colis", "livraison", "parcel", "delivery", "paiement", "payment",
    "rembours", "refund", "amende", "facture", "invoice", "wallet", "gift", "cadeau", "bonus", "gagnant", "winner",
    "urgent", "authenticat", "identif", "validation", "reactiv"];
  // Lettres d'autres alphabets qui imitent le latin, et chiffres qui imitent des lettres.
  const CONFUSABLES = { "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "у": "y", "х": "x", "і": "i", "ј": "j",
    "ѕ": "s", "ԁ": "d", "ɡ": "g", "һ": "h", "ӏ": "l", "α": "a", "ο": "o", "ν": "v", "ρ": "p", "τ": "t", "υ": "u" };
  const LEET = { "0": "o", "1": "l", "3": "e", "4": "a", "5": "s", "7": "t", "@": "a", "$": "s" };
  const swap = (s, map) => [...s].map((c) => map[c] || c).join("");

  // Au-delà, on arrête la personne AVANT d'ouvrir la page. En dessous, Charle surveille la page sans déranger.
  const INTERRUPT = 45;
  // Sur la page : un site au moins aussi louche qui demande carte, code SMS, RIB ou mot de passe → alerte.
  const ALERT = 25;

  function parse(url) {
    try {
      const u = new URL(url);
      if (u.protocol !== "http:" && u.protocol !== "https:") return null;
      return u;
    } catch (e) { return null; }
  }
  const normHost = (host) => host.toLowerCase().replace(/\.$/, "").replace(/^www\./, "");
  const isIP = (host) => /^\d{1,3}(\.\d{1,3}){3}$/.test(host) || host.startsWith("[");
  // Box, routeur, NAS, imprimante, serveur de dev : jamais jugés (et jamais envoyés au serveur).
  function isPrivate(host) {
    host = normHost(host);
    if (host === "localhost" || host.endsWith(".localhost") || host.endsWith(".local") || host === "[::1]") return true;
    if (/^\[(fc|fd|fe80)/.test(host)) return true;
    const m = host.match(/^(\d+)\.(\d+)\.\d+\.\d+$/);
    if (!m) return false;
    const a = +m[1], b = +m[2];
    return a === 10 || a === 127 || (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168) || (a === 169 && b === 254);
  }
  // Espaces de stockage en ligne servis par chemin (storage.googleapis.com/<seau>/page.html) : la page est
  // déposée par n'importe qui, même si l'adresse est celle de Google, d'Amazon ou d'Oracle.
  const BUCKET = new RegExp("^(s3([.-][a-z0-9-]+)?\\.amazonaws\\.com|storage\\.googleapis\\.com|firebasestorage\\.googleapis\\.com" +
    "|objectstorage\\.[a-z0-9-]+\\.oraclecloud\\.com|([a-z0-9-]+\\.)?objectstorage\\.[a-z0-9-]+\\.oci\\.customer-oci\\.com)$");
  const WEB_PAGE = /\.(s?html?|xhtml|php|svg)$/i;

  // Adresse email glissée dans le lien (en clair, ou encodée en base64) : les kits de phishing ciblé la lisent
  // pour afficher un faux écran de connexion « à ton nom ».
  const EMAIL = /[a-z0-9._%+-]+@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}/i;
  function hasB64Email(text) {
    for (const token of text.match(/[A-Za-z0-9+/_-]{12,}={0,2}/g) || []) {
      try {
        const b64 = token.replace(/-/g, "+").replace(/_/g, "/").replace(/=+$/, "");
        if (EMAIL.test(atob(b64 + "=".repeat((4 - (b64.length % 4)) % 4)))) return true;
      } catch (e) { /* pas du base64 */ }
    }
    return false;
  }
  const decode = (s) => { try { return decodeURIComponent(s); } catch (e) { return s; } };
  function hiddenEmail(u) {
    const fragment = decode(u.hash.slice(1)), query = decode(u.search.slice(1));
    if (EMAIL.test(fragment) || hasB64Email(fragment)) return "fragment";
    return hasB64Email(query) ? "query" : null;
  }

  // Punycode (RFC 3492) → Unicode, pour voir les lettres déguisées : « xn--pypal-4ve » est « pаypal » (а cyrillique).
  function punyDecode(input) {
    const base = 36, tMin = 1, tMax = 26;
    let n = 128, i = 0, bias = 72;
    const b = input.lastIndexOf("-");
    const out = b > 0 ? [...input.slice(0, b)].map((c) => c.codePointAt(0)) : [];
    for (let idx = b > 0 ? b + 1 : 0; idx < input.length;) {
      const oldi = i;
      for (let w = 1, k = base; ; k += base) {
        if (idx >= input.length) return null;
        const c = input.charCodeAt(idx++);
        const digit = c >= 48 && c <= 57 ? c - 22 : c >= 97 && c <= 122 ? c - 97 : c >= 65 && c <= 90 ? c - 65 : base;
        if (digit >= base) return null;
        i += digit * w;
        const t = k <= bias ? tMin : k >= bias + tMax ? tMax : k - bias;
        if (digit < t) break;
        w *= base - t;
      }
      const len = out.length + 1;
      let delta = oldi === 0 ? Math.floor((i - oldi) / 700) : Math.floor((i - oldi) / 2);
      delta += Math.floor(delta / len);
      let k = 0;
      for (; delta > ((base - tMin) * tMax) >> 1; k += base) delta = Math.floor(delta / (base - tMin));
      bias = k + Math.floor(((base - tMin + 1) * delta) / (delta + 38));
      n += Math.floor(i / len);
      i %= len;
      out.splice(i++, 0, n);
    }
    try { return String.fromCodePoint(...out); } catch (e) { return null; }
  }
  const unicodeLabel = (label) => (label.startsWith("xn--") && punyDecode(label.slice(4))) || label;
  const unicodeName = (name) => name.split(".").map(unicodeLabel).join(".");

  // Domaine « propriétaire » de l'adresse. Sur un hébergeur partagé, c'est le sous-domaine de la personne.
  function siteOf(host) {
    host = normHost(host);
    if (isIP(host)) return { site: host, sub: [], kind: "ip" };
    if (BUCKET.test(host)) return { site: host, sub: [], kind: "path", bucket: true };
    const labels = host.split(".");
    for (let i = 1; i < labels.length; i++) {
      const suffix = labels.slice(i).join(".");
      if (TENANT_HOSTS.has(suffix) || BUCKET.test(suffix)) return { site: labels.slice(i - 1).join("."), sub: labels.slice(0, i - 1), kind: "tenant", platform: suffix };
    }
    const n = labels.length >= 3 && MULTI_SUFFIXES.has(labels.slice(-2).join(".")) ? 3 : 2;
    const site = labels.slice(-n).join(".");
    return { site, sub: labels.slice(0, -n), kind: PATH_HOSTS.has(host) || PATH_HOSTS.has(site) ? "path" : "own" };
  }
  const official = (site, brand) => BRANDS[brand].some((d) => site === d || site.endsWith("." + d));
  const officialBrand = (site) => Object.keys(BRANDS).find((b) => official(site, b)) || null;

  // Nom fabriqué par une machine : « gcis76dhd8kdj9 », « x7k2p9qz », « a1b2c3d4e5f6… ». Un vrai nom se lit.
  function looksGenerated(label) {
    const s = label.replace(/-/g, "");
    if (s.length < 8 || s.startsWith("xn")) return false;
    const digits = (s.match(/\d/g) || []).length;
    const letters = s.length - digits;
    if (digits >= 2 && letters >= 2 && (s.match(/\d+|[a-z]+/g) || []).length >= 4) return true; // lettres et chiffres mêlés
    if (/^[0-9a-f]{16,}$/.test(s) && digits >= 3) return true;                                 // identifiant hexadécimal
    if (digits === 0 && s.length >= 10) {
      const vowels = (s.match(/[aeiouy]/g) || []).length;
      if (vowels / s.length < 0.2 || /[^aeiouy]{6,}/.test(s)) return true;                     // illisible
    }
    return false;
  }

  function distance(a, b) { // Damerau-Levenshtein (transpositions adjacentes)
    const d = Array.from({ length: a.length + 1 }, (_, i) => [i, ...Array(b.length).fill(0)]);
    for (let j = 1; j <= b.length; j++) d[0][j] = j;
    for (let i = 1; i <= a.length; i++) {
      for (let j = 1; j <= b.length; j++) {
        d[i][j] = Math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] !== b[j - 1] ? 1 : 0));
        if (i > 1 && j > 1 && a[i - 1] === b[j - 2] && a[i - 2] === b[j - 1]) d[i][j] = Math.min(d[i][j], d[i - 2][j - 2] + 1);
      }
    }
    return d[a.length][b.length];
  }

  // Le libellé EST la marque, ou la marque collée à un mot-appât ou des chiffres (pas « amelie », « outlookindia »).
  function cites(token, key) {
    if (token === key) return true;
    const rests = [token.startsWith(key) ? token.slice(key.length) : null, token.endsWith(key) ? token.slice(0, -key.length) : null];
    return rests.some((r) => r && (/^\d+$/.test(r) || AFFIXES.has(r)));
  }

  // name = la partie de l'adresse choisie par le propriétaire du site ; sld = son libellé principal.
  function brandReasons(name, sld, owner) {
    const skeleton = swap(name, CONFUSABLES);
    const tokens = skeleton.split(/[.\-_]/).filter(Boolean);
    const sldSkeleton = swap(swap(sld, CONFUSABLES), LEET).replace(/rn/g, "m").replace(/vv/g, "w");
    const sldFlat = sldSkeleton.replace(/-/g, "");
    for (const brand of Object.keys(BRANDS)) {
      const key = brand.replace(/-/g, "");
      const real = BRANDS[brand][0];
      const cited = WHOLE_LABEL_ONLY.has(brand) ? tokens.includes(key)
        : tokens.some((t) => cites(t, key)) || (brand.includes("-") && skeleton.includes(brand));
      if (cited) return [{ id: "brand_in_host", weight: 60, text: `L'adresse parle de « ${brand} », mais ce n'est pas leur site. Le vrai, c'est ${real}.` }];
      // Une lettre d'écart sur un nom court arrive aussi par hasard (« minted » / « vinted ») : soupçon, pas alerte.
      if (key.length >= 6 && !WHOLE_LABEL_ONLY.has(brand) && sldFlat !== key && distance(sldFlat, key) <= (key.length < 8 ? 1 : 2)) {
        return [{ id: "typosquat", weight: key.length >= 8 ? 60 : 35, text: `« ${owner.site} » imite ${real} à une ou deux lettres près.` }];
      }
      if (sld !== sldSkeleton && sldFlat === key) {
        return [{ id: "typosquat", weight: 60, text: `« ${owner.site} » maquille ses lettres pour ressembler à ${real}.` }];
      }
      // « googleuser », « paypalx » : la marque suivie d'autre chose, dans le nom même du site.
      if (!WHOLE_LABEL_ONLY.has(brand) && key.length >= 5 && sldFlat.startsWith(key) && sldFlat !== key) {
        return [{ id: "brand_like", weight: 20, text: `Son nom commence comme « ${brand} », mais ce n'est pas leur site (le vrai, c'est ${real}).` }];
      }
    }
    return [];
  }

  // Note de méfiance d'une adresse (0 = rien à signaler) et ses raisons, de la plus grave à la moins grave.
  // hops = nombre de sites traversés automatiquement juste avant d'arriver ici (vu par background.js).
  function urlRisk(url, { hops = 0 } = {}) {
    const u = parse(url);
    if (!u) return { score: 0, reasons: [], interrupt: false };
    const host = normHost(u.hostname);
    if (isPrivate(host)) return { score: 0, reasons: [], interrupt: false };
    const owner = siteOf(host);
    const reasons = [];
    const add = (id, weight, text) => reasons.push({ id, weight, text });

    if (u.protocol === "http:") add("http", 10, "Pas de cadenas : ce que tu tapes ici peut être lu en chemin.");
    // Un site officiel n'est pas soupçonné. Une page perso hébergée chez Google ou Amazon, si : le nom de
    // l'hébergeur ne dit rien de celui qui l'a publiée.
    if (!(owner.kind === "own" && officialBrand(owner.site))) {
      // Libellés en clair (punycode décodé) : c'est ce que la personne voit, et ce que les imitateurs soignent.
      const sld = unicodeLabel(owner.site.split(".")[0]);
      const named = [...owner.sub.map(unicodeLabel), sld]; // ce que le propriétaire du site a choisi
      if (u.username || u.password) add("userinfo", 60, "L'adresse cache le vrai site derrière un « @ ».");
      if (owner.kind === "ip") add("ip_host", 30, "Des chiffres au lieu d'un nom : les vrais services ont un nom.");
      else if (owner.kind !== "path") reasons.push(...brandReasons(owner.kind === "tenant" ? named.join(".") : unicodeName(host), sld, owner));
      if (host.includes("xn--")) add("idn", 15, "Des lettres d'autres alphabets se cachent dans le nom.");
      if (owner.kind !== "ip" && named.some(looksGenerated)) add("generated", 25, "Son nom a l'air fabriqué par un robot (une suite de lettres et de chiffres au hasard).");
      if (owner.kind === "tenant") add("shared", 15, `C'est une page perso sur ${owner.platform} : n'importe qui peut en créer une.`);
      if (owner.kind === "path" && u.pathname.length > 1) {
        if (owner.bucket && WEB_PAGE.test(u.pathname)) {
          add("storage_page", 35, "Cette page est un fichier déposé dans un espace de stockage en ligne : aucune banque ni messagerie ne te fait te connecter là.");
        } else {
          add("shared", owner.bucket ? 25 : 15, owner.bucket
            ? "Cette page sort directement d'un espace de stockage en ligne : n'importe qui peut en déposer une."
            : `C'est une page publiée sur ${owner.site} : n'importe qui peut en créer une.`);
        }
      }
      const email = hiddenEmail(u);
      if (email === "fragment") add("hidden_email", 45, "Ton adresse email est cachée dans le lien, pour t'afficher un faux écran de connexion « à ton nom ».");
      else if (email === "query") add("hidden_email", 20, "Le lien cache une adresse email sous un code illisible.");
      const tld = host.split(".").pop();
      if (owner.kind !== "ip" && RISKY_TLDS.has(tld)) add("risky_tld", 15, `Son adresse finit en « .${tld} », une terminaison que les arnaqueurs adorent.`);
      if (owner.sub.length >= 4) add("deep_subdomains", 10, "Un nom à rallonge, pour cacher le vrai site au milieu.");
      if ((sld.match(/-/g) || []).length >= 3) add("hyphens", 10, "Plein de mots collés par des tirets, comme les faux sites.");
      const baits = BAIT.filter((w) => host.includes(w));
      if (baits.length) add("bait_words", baits.length >= 2 ? 15 : 10, `L'adresse contient des mots-appâts (${baits.slice(0, 3).join(", ")}).`);
    }
    if (hops >= 2) add("redirects", 20, `Tu es passé par ${hops} autres sites en quelques secondes avant d'arriver ici.`);

    reasons.sort((a, b) => b.weight - a.weight);
    const score = Math.min(100, reasons.reduce((s, r) => s + r.weight, 0));
    return { score, reasons, interrupt: score >= INTERRUPT };
  }

  // Marque dont la page se réclame (son titre, son grand titre) alors qu'elle n'est pas sur le site officiel.
  // Pas le texte entier : « Continuer avec Google » est partout et ne prouve rien.
  function brandOnPage(text, url) {
    const u = parse(url);
    if (!u) return null;
    const owner = siteOf(u.hostname);
    const hay = text.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
    for (const brand of Object.keys(BRANDS)) {
      if (brand.length < 4 || WHOLE_LABEL_ONLY.has(brand)) continue;
      const words = brand === "laposte" ? "la ?poste" : brand === "creditagricole" ? "credit ?agricole"
        : brand === "societegenerale" ? "societe ?generale" : brand === "labanquepostale" ? "la ?banque ?postale"
          : brand === "caisse-epargne" ? "caisse d.epargne" : brand.replace(/-/g, "[ -]?");
      if (new RegExp(`\\b${words}\\b`).test(hay) && !(owner.kind === "own" && official(owner.site, brand))) return brand;
    }
    return null;
  }

  const api = { urlRisk, brandOnPage, siteOf, looksGenerated, isPrivate, INTERRUPT, ALERT, BRANDS };
  if (typeof module !== "undefined") module.exports = api; // tests (node)
  else globalThis.CharlesRisk = api;
})();
