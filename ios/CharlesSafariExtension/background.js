// Charles — background. Tri en deux temps pour ne jamais ralentir la navigation :
// 1. « lookup » natif : liste locale, instantané, rien ne sort de l'iPhone. 99,9 % des pages s'arrêtent là.
// 2. Lien listé → la page est remplacée AUSSITÔT par blocked.html, qui montre la confirmation serveur en direct.
//    (Avant : on attendait le serveur, jusqu'à 15 s, pendant que la page dangereuse continuait de se charger.)
// Site « louche » (ni dangereux ni sûr) : la personne peut y aller accompagnée. Charle reste alors affiché
// en haut à droite du site (escort.js, injecté sur ce site uniquement) pour signaler à tout moment.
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
// ou fausse alerte levée par le serveur.
async function allowed() {
  const store = api.storage.session || api.storage.local;
  const { allow = [] } = await store.get("allow");
  return { store, allow };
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
async function trustedHosts() {
  const { trusted = [] } = await api.storage.local.get("trusted");
  return trusted;
}

api.webNavigation.onBeforeNavigate.addListener(async (details) => {
  if (details.frameId !== 0) return;
  const url = details.url;
  if (!url.startsWith("http:") && !url.startsWith("https:")) return;
  if (isClean(url)) return; // retour arrière, rechargement, lien déjà vu : zéro appel natif
  latest.set(details.tabId, url);

  let reply;
  try {
    reply = await api.runtime.sendNativeMessage(NATIVE, { type: "lookup", url });
  } catch (e) {
    return; // En cas de doute technique, on ne casse jamais la navigation.
  }
  if (latest.get(details.tabId) !== url) return; // la personne est déjà ailleurs
  if (!reply || reply.listed !== true) { markClean(url); return; }

  const { allow } = await allowed();
  if (allow.includes(url)) return;

  // Site accompagné ou déclaré sûr : pas d'écran « louche » de plus, mais un lien CONFIRMÉ dangereux est
  // toujours bloqué (un même nom d'hôte peut héberger des pages piégées, ex. sites.google.com).
  const host = hostOf(url);
  if ((await escorted()).escort.includes(host) || (await trustedHosts()).includes(host)) {
    let verdict;
    try { verdict = (await api.runtime.sendNativeMessage(NATIVE, { type: "confirm", url }))?.verdict; } catch (e) { return; }
    if (verdict !== "malicious" || latest.get(details.tabId) !== url) return;
  }

  api.tabs.update(details.tabId, {
    url: api.runtime.getURL("blocked.html") + "?h=" + encodeURIComponent(reply.host || host) + "&u=" + encodeURIComponent(url),
  });
});

// Charle s'affiche sur chaque page du site accompagné, et nulle part ailleurs (aucun coût pour les autres sites).
api.webNavigation.onDOMContentLoaded.addListener(async (details) => {
  if (details.frameId !== 0) return;
  if (!(await escorted()).escort.includes(hostOf(details.url))) return;
  try {
    await api.scripting.executeScript({ target: { tabId: details.tabId }, files: ["escort.js"] });
  } catch (e) { /* page spéciale ou onglet fermé : rien à faire */ }
});

api.tabs.onRemoved.addListener((tabId) => latest.delete(tabId));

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
        const { store, allow } = await allowed();
        allow.push(message.url);
        await store.set({ allow: allow.slice(-50) });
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
          await api.storage.local.set({ trusted: trusted.slice(-200) });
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
