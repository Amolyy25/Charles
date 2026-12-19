// Charles — background. Tri en trois temps pour ne jamais ralentir la navigation :
// 1. « lookup » natif : liste locale, instantané, rien ne sort de l'iPhone. 99,9 % des pages s'arrêtent là.
// 2. Lien listé → la page est remplacée AUSSITÔT par blocked.html, qui montre la confirmation serveur en direct.
//    (Avant : on attendait le serveur, jusqu'à 15 s, pendant que la page dangereuse continuait de se charger.)
// 3. Flair local (risk.js) : adresse fabriquée, imitation de marque, rebonds entre sites… Très louche → on
//    s'arrête avant la page ; un peu louche → la page s'ouvre et Charle la surveille (escort.js, sur chaque
//    page) : si elle demande soudain la carte, le code SMS, le RIB ou un mot de passe, il prévient à ce moment-là.
// Site « louche » : la personne peut y aller accompagnée. Charle reste alors affiché en haut à droite du site
// pour signaler à tout moment.
const api = typeof browser !== "undefined" ? browser : chrome;
const NATIVE = "application.id";
const CLEAN_TTL = 10 * 60 * 1000; // une adresse vérifiée propre n'est pas revérifiée pendant 10 min
const CLEAN_MAX = 500;

// Mémoire vive : perdue quand Safari endort le background, ce qui est sans gravité (on revérifie).
const clean = new Map();   // url -> expiration
const latest = new Map();  // tabId -> dernière url demandée (ignore les réponses d'une navigation dépassée)

function isClean(url) {
  const until = clean.get(url);
  if (until === undefined) return false;
  if (until > Date.now()) return true;
  clean.delete(url);
  return false;
}

function markClean(url) {
  clean.delete(url);
  clean.set(url, Date.now() + CLEAN_TTL);
  if (clean.size > CLEAN_MAX) clean.delete(clean.keys().next().value); // la plus ancienne
}

// Pages à ne plus intercepter (mémoire de session uniquement) : ouvertes malgré l'avertissement,
// ou fausse alerte levée par le serveur. Le flair local juge l'hôte, pas la page : une fois le site ouvert
// malgré lui (allowHosts), il ne l'arrête plus à chaque lien. La liste, elle, reste vérifiée page par page.
async function allowed() {
  const store = api.storage.session || api.storage.local;
  const { allow = [], allowHosts = [] } = await store.get(["allow", "allowHosts"]);
  return { store, allow, allowHosts };
}

// Sites où Charle accompagne la personne (mémoire de session : oublié à la fermeture de Safari).
// Gardée en mémoire tant que le background est réveillé : une seule lecture du stockage, pas une par page.
let escortCache = null;
async function escorted() {
  const store = api.storage.session || api.storage.local;
  if (!escortCache) escortCache = (await store.get("escort")).escort || [];
  return { store, escort: escortCache };
}
async function saveEscort(store, list) {
  escortCache = list;
  await store.set({ escort: list });
}
const hostOf = (url) => { try { return new URL(url).hostname; } catch (e) { return ""; } };

// Sites que la personne a déclarés sûrs (« Ce site est sûr ») : Charle n'alerte plus dessus, sur cet iPhone.
// Stockage durable ; un humain revoit aussi le site pour corriger la liste pour tout le monde.
// Gardée en mémoire comme escortCache : demandée à chaque page, lue une seule fois par réveil.
let trustedCache = null;
async function trustedHosts() {
  if (!trustedCache) trustedCache = (await api.storage.local.get("trusted")).trusted || [];
  return trustedCache;
}

// Sites traversés automatiquement juste avant la page (pages qui « chargent » puis renvoient ailleurs).
// Une navigation lancée moins de HOP_WINDOW après la précédente, dans le même onglet, prolonge la chaîne ;
// au-delà, c'est la personne qui a cliqué : la chaîne repart de zéro.
const HOP_WINDOW = 10000;
const trail = new Map(); // tabId -> [{ site, t }]
function noteNavigation(tabId, url) {
  const now = Date.now();
  const site = CharlesRisk.siteOf(hostOf(url)).site;
  const list = trail.get(tabId) || [];
  const last = list[list.length - 1];
  if (last && now - last.t > HOP_WINDOW) list.length = 0;
  if (last && last.site === site && list.length) last.t = now;
  else list.push({ site, t: now });
  trail.set(tabId, list.slice(-6));
}
const hopsBefore = (tabId) => Math.max(0, (trail.get(tabId) || []).length - 1);

// Vérifie l'adresse d'un onglet : liste locale (natif) + flair local (risk.js). Rien ne sort de l'iPhone.
// Appelée au départ d'une navigation (force), puis à son arrivée et par le script de page : une redirection
// serveur change l'adresse sans nouveau départ, et Safari ne signale pas toujours chaque navigation.
async function inspect(tabId, url, force) {
  if (!url.startsWith("http:") && !url.startsWith("https:")) return;
  if (!force && latest.get(tabId) === url) return; // déjà vue pour cette navigation
  latest.set(tabId, url);
  noteNavigation(tabId, url);
  const hops = hopsBefore(tabId);
  const risk = CharlesRisk.urlRisk(url, { hops });

  let reply = null;
  if (!isClean(url)) { // retour arrière, rechargement, lien déjà vu : zéro appel natif
    try { reply = await api.runtime.sendNativeMessage(NATIVE, { type: "lookup", url }); } catch (e) { /* le flair suffit */ }
    if (latest.get(tabId) !== url) return; // la personne est déjà ailleurs
    if (reply && reply.listed !== true) markClean(url);
  }
  const listed = reply?.listed === true;
  if (!listed && !risk.interrupt) return; // louche sans plus : la page s'ouvre, Charle la surveille (escort.js)

  const host = hostOf(url);
  const { allow, allowHosts } = await allowed();
  if (allow.includes(url) || (!listed && allowHosts.includes(host))) return;

  // Site accompagné ou déclaré sûr : pas d'écran « louche » de plus, mais un lien CONFIRMÉ dangereux est
  // toujours bloqué (un même nom d'hôte peut héberger des pages piégées, ex. sites.google.com).
  if ((await escorted()).escort.includes(host) || (await trustedHosts()).includes(host)) {
    if (!listed) return;
    let verdict;
    try { verdict = (await api.runtime.sendNativeMessage(NATIVE, { type: "confirm", url }))?.verdict; } catch (e) { return; }
    if (verdict !== "malicious") return;
  }
  if (latest.get(tabId) !== url) return;

  // Listé : blocked.html confirme auprès du serveur. Simple flair (k=risk) : il explique pourquoi, sans serveur.
  api.tabs.update(tabId, {
    url: api.runtime.getURL("blocked.html") + "?h=" + encodeURIComponent(reply?.host || host) + "&u=" + encodeURIComponent(url) +
      (listed ? "" : "&k=risk&n=" + hops),
  });
}

api.webNavigation.onBeforeNavigate.addListener((details) => {
  if (details.frameId === 0) inspect(details.tabId, details.url, true);
});
api.webNavigation.onCommitted.addListener((details) => {
  if (details.frameId === 0) inspect(details.tabId, details.url, false); // adresse finale, après redirections
});

api.tabs.onRemoved.addListener((tabId) => { latest.delete(tabId); trail.delete(tabId); });

// Capture de l'écran visible, compressée au plus petit qui reste lisible : on essaie des réglages de plus en
// plus légers jusqu'à passer sous SCREENSHOT_TARGET. JPEG ré-encodé = aucune métadonnée conservée.
const SCREENSHOT_TARGET = 120 * 1024;
const SCREENSHOT_MAX = 300 * 1024; // = limite du serveur : au-delà, on n'envoie pas d'image
const ATTEMPTS = [[640, 0.55], [540, 0.45], [440, 0.4], [360, 0.35]]; // [largeur, qualité]

async function capture(windowId) {
  const raw = await api.tabs.captureVisibleTab(windowId, { format: "jpeg", quality: 60 });
  const img = await createImageBitmap(await (await fetch(raw)).blob());
  let best;
  for (const [width, quality] of ATTEMPTS) {
    const scale = Math.min(1, width / img.width);
    const canvas = new OffscreenCanvas(Math.round(img.width * scale), Math.round(img.height * scale));
    const ctx = canvas.getContext("2d");
    ctx.imageSmoothingQuality = "high";
    ctx.drawImage(img, 0, 0, canvas.width, canvas.height);
    best = await canvas.convertToBlob({ type: "image/jpeg", quality });
    if (best.size <= SCREENSHOT_TARGET) break;
  }
  img.close();
  if (!best || best.size > SCREENSHOT_MAX) return undefined; // trop lourde même compressée : l'adresse partira seule
  return await new Promise((ok) => { const r = new FileReader(); r.onload = () => ok(r.result); r.readAsDataURL(best); });
}

api.runtime.onMessage.addListener((message, sender, sendResponse) => {
  (async () => {
    switch (message.type) {
      case "allow": {
        const { store, allow, allowHosts } = await allowed();
        allow.push(message.url);
        const host = hostOf(message.url);
        const hosts = allowHosts.filter((h) => h !== host);
        if (host) hosts.push(host);
        await store.set({ allow: allow.slice(-50), allowHosts: hosts.slice(-50) });
        sendResponse({ ok: true });
        break;
      }
      case "escort": { // depuis blocked.html : « Oui, accompagne-moi »
        const { store, escort } = await escorted();
        const host = hostOf(message.url);
        const next = escort.filter((h) => h !== host);
        if (host) next.push(host);
        await saveEscort(store, next.slice(-20));
        sendResponse({ ok: !!host });
        break;
      }
      case "pageState": { // depuis escort.js, sur chaque page : que doit faire Charle ici ?
        const tabId = sender.tab?.id;
        const url = sender.tab?.url || "";
        // Filet de sécurité, sans attendre : seulement si le background vient de se réveiller et n'a donc pas
        // suivi la navigation de cet onglet (sinon onBeforeNavigate/onCommitted l'ont déjà vérifiée).
        if (tabId !== undefined && !latest.has(tabId)) inspect(tabId, url, false);
        const host = hostOf(url);
        sendResponse({
          escort: (await escorted()).escort.includes(host),
          trusted: (await trustedHosts()).includes(host),
          hops: tabId === undefined ? 0 : hopsBefore(tabId),
        });
        break;
      }
      case "unescort": { // depuis escort.js : « Plus besoin, merci »
        const { store, escort } = await escorted();
        const host = hostOf(sender.tab?.url || "");
        await saveEscort(store, escort.filter((h) => h !== host));
        sendResponse({ ok: true });
        break;
      }
      case "capture": // depuis escort.js, Charle caché le temps de la photo. Échec = pas d'image (jamais l'originale).
        try { sendResponse({ screenshot: await capture(sender.tab.windowId) }); } catch (e) { sendResponse({}); }
        break;
      case "reportForReview": { // l'adresse est celle de l'onglet, jamais celle du message
        const screenshot = typeof message.screenshot === "string" ? message.screenshot : undefined;
        const claim = message.claim === "safe" ? "safe" : "dangerous";
        // Une adresse du réseau local (box, NAS…) ne quitte jamais l'iPhone.
        if (CharlesRisk.isPrivate(hostOf(sender.tab?.url || ""))) { sendResponse({ ok: false }); break; }
        try {
          sendResponse(await api.runtime.sendNativeMessage(NATIVE,
            { type: "reportForReview", url: sender.tab?.url || "", screenshot, claim }));
        } catch (e) {
          sendResponse({ ok: false });
        }
        break;
      }
      case "trust": { // « Ce site est sûr » accepté : plus d'alerte, et Charle n'a plus besoin d'accompagner
        const host = hostOf(sender.tab?.url || "");
        if (host) {
          const trusted = (await trustedHosts()).filter((h) => h !== host);
          trusted.push(host);
          trustedCache = trusted.slice(-200);
          await api.storage.local.set({ trusted: trustedCache });
          const { store, escort } = await escorted();
          await saveEscort(store, escort.filter((h) => h !== host));
        }
        sendResponse({ ok: !!host });
        break;
      }
      case "confirm":
      case "analyze":
      case "report":
        try {
          sendResponse(await api.runtime.sendNativeMessage(NATIVE, { type: message.type, url: message.url }));
        } catch (e) {
          sendResponse({ error: "unavailable", ok: false });
        }
        break;
      default:
        sendResponse({});
    }
  })();
  return true; // réponse asynchrone
});
