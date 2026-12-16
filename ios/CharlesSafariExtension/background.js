// Charles — background. Toute la logique (normalisation, snapshot, serveur) est dans le handler natif.
// Ici : écouter la navigation, interroger le natif, rediriger vers blocked.html.
const api = typeof browser !== "undefined" ? browser : chrome;
const NATIVE = "application.id";

// Pages que l'utilisateur a choisi d'ouvrir malgré l'avertissement (mémoire de session uniquement).
async function allowed() {
  const store = api.storage.session || api.storage.local;
  const { allow = [] } = await store.get("allow");
  return { store, allow };
}

api.webNavigation.onBeforeNavigate.addListener(async (details) => {
  if (details.frameId !== 0) return;
  let parsed;
  try { parsed = new URL(details.url); } catch { return; }
  if (parsed.protocol !== "http:" && parsed.protocol !== "https:") return;

  const { allow } = await allowed();
  if (allow.includes(details.url)) return;

  let reply;
  try {
    reply = await api.runtime.sendNativeMessage(NATIVE, { type: "check", url: details.url });
  } catch (e) {
    return; // En cas de doute technique, on ne casse jamais la navigation.
  }
  if (!reply || (reply.verdict !== "malicious" && reply.verdict !== "suspicious")) return;

  const target = api.runtime.getURL("blocked.html") +
    "?v=" + encodeURIComponent(reply.verdict) +
    "&h=" + encodeURIComponent(reply.host || parsed.hostname) +
    "&u=" + encodeURIComponent(details.url);
  api.tabs.update(details.tabId, { url: target });
});

api.runtime.onMessage.addListener((message, sender, sendResponse) => {
  (async () => {
    if (message.type === "allow") {
      const { store, allow } = await allowed();
      allow.push(message.url);
      await store.set({ allow: allow.slice(-50) });
      sendResponse({ ok: true });
    } else if (message.type === "report") {
      try {
        sendResponse(await api.runtime.sendNativeMessage(NATIVE, { type: "report", url: message.url }));
      } catch (e) {
        sendResponse({ ok: false });
      }
    }
  })();
  return true; // réponse asynchrone
});
