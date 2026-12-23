// Page affichée dès qu'un lien est dans la liste locale, ou que le flair local (risk.js) le trouve très louche
// (k=risk : pas de liste, donc pas de serveur à interroger). Charle raconte ce qui se passe, puis donne son avis.
const api = typeof browser !== "undefined" ? browser : chrome;
const $ = (id) => document.getElementById(id);
const q = new URLSearchParams(location.search);
// N'accepte qu'une vraie URL http(s) : jamais javascript:, data:, etc. (la page est ouvrable avec n'importe quel paramètre).
function safeHttpURL(raw) {
  try { const u = new URL(raw); return (u.protocol === "http:" || u.protocol === "https:") ? u.href : ""; } catch (e) { return ""; }
}
const original = safeHttpURL(q.get("u") || "");
const host = q.get("h") || "";
const flagged = q.get("k") === "risk";
const risk = original && globalThis.CharlesRisk ? CharlesRisk.urlRisk(original, { hops: Number(q.get("n")) || 0 }) : null;

const main = document.documentElement; // l'humeur colore tout l'écran
const charle = CharlesMascot.create({ mood: "thinking" });
$("charle").append(charle.svg);
const MOODS = { danger: "protecting", warn: "alert", clear: "celebrating" };
function setState(state) {
  main.dataset.state = state;
  charle.mood(MOODS[state]);
}
const send = async (type) => {
  try { return await api.runtime.sendMessage({ type, url: original }); } catch (e) { return null; }
};
function say(title, sub = "") {
  $("say").textContent = title;
  $("sub").textContent = sub;
  $("sub").hidden = !sub;
}
const show = (id, on = true) => { $(id).hidden = !on; };

// --- Vérification ---------------------------------------------------------------------
async function verify() {
  $("host").textContent = host;
  if (!original) return warn(false);
  if (flagged) return suspect();

  const slow = setTimeout(() => say("Mon serveur traîne un peu…", "Je reste avec toi."), 4000);
  const reply = await send("confirm");
  clearTimeout(slow);

  const verdict = reply && reply.verdict;
  if (verdict === "malicious") return danger();
  if (verdict === "suspicious") return warn(reply.confirmed === true);
  if (verdict === "safe") return risk && risk.interrupt ? suspect() : clear();
  warn(false); // réponse inattendue : jamais de feu vert sans confirmation
}

function settle(state, title) {
  setState(state);
  document.title = title;
  show("site", !!host);
  show("actions");
  show("footer", !!original);
  if (!original) show("continue", false);
  $("say").focus(); // lecteur d'écran : annonce ce que dit Charle
}

function danger() {
  say("Stop ! Ce site est un piège.", "Il essaie de voler des mots de passe ou de l'argent. Je l'ai bloqué.");
  settle("danger", "Charle : site dangereux");
}

// Ni dangereux ni sûr : on laisse y aller, et Charle propose de venir avec.
function warn(confirmed) {
  if (confirmed) say("Hmm, ce site est louche.", "Tu peux y aller. Tu veux que je t'accompagne ?");
  else say("Hmm, je ne suis pas sûr.", "Je n'ai pas pu vérifier ce site. Tu veux que je t'accompagne ?");
  settle("warn", "Charle : site louche");
  mid(true);
}

// Boutons du site louche : accompagner en premier, demi-tour en second, y aller seul sans confirmation.
function mid(on) {
  const can = on && !!original;
  show("escort", can);
  const analyzed = !$("findings").hidden; // une seule analyse suffit
  show("look", can && !analyzed);
  show("look-note", can && !analyzed);
  $("back").className = can ? "btn secondary" : "btn primary";
  $("continue").textContent = can ? "Y aller seul" : "Ouvrir quand même";
  show("footer", !can && !!original); // accompagnée, la personne signale directement depuis Charle sur le site
}

// Pas dans les listes, mais l'adresse elle-même trahit l'arnaque : on dit pourquoi, et on propose de venir.
function suspect() {
  say("Hmm, ce site est louche.", "Tu peux y aller, mais regarde pourquoi. Tu veux que je t'accompagne ?");
  const list = $("why-list");
  list.textContent = "";
  for (const r of (risk ? risk.reasons : []).slice(0, 3)) {
    const li = document.createElement("li");
    li.dataset.tone = "bad";
    li.textContent = r.text;
    list.append(li);
  }
  show("why", list.childElementCount > 0);
  settle("warn", "Charle : site louche");
  mid(true);
}

function clear() {
  setState("clear");
  document.title = "Charle : tout va bien";
  say("Fausse alerte, tout va bien !", "J'ouvre le site…");
  show("clear-actions");
  $("say").focus();
  let opened = false;
  const open = async () => {
    if (opened) return;
    opened = true;
    await send("allow"); // ne plus intercepter ce lien pendant la session
    location.replace(original);
  };
  $("open-now").addEventListener("click", open);
  setTimeout(open, 1500);
}

// Sans écouteur tactile, Safari iOS n'applique pas :active : les boutons ne s'enfonceraient pas.
document.addEventListener("touchstart", () => {}, { passive: true });

// --- Boutons ------------------------------------------------------------------------------
function goBack() {
  if (history.length > 1) history.back();
  else location.replace("about:blank");
}
$("back").addEventListener("click", goBack);
$("confirm-back").addEventListener("click", goBack);

$("continue").addEventListener("click", async () => {
  if (main.dataset.state === "warn") { // site louche : pas de mise en garde de plus, c'est son choix
    await send("allow");
    return location.replace(original);
  }
  show("actions", false);
  show("confirm");
  $("confirm-title").focus();
});
$("confirm-go").addEventListener("click", async () => {
  if (!original) return;
  await send("allow");
  location.replace(original);
});

$("report").addEventListener("click", async () => {
  const button = $("report"), status = $("report-status"), label = button.textContent;
  button.disabled = true;
  button.textContent = "J'envoie…";
  const ok = (await send("report"))?.ok === true;
  button.textContent = label;
  button.disabled = false;
  status.classList.toggle("done", ok);
  status.textContent = ok ? "✓ Signalé, merci !" : "Ça n'a pas marché. Réessaie plus tard.";
  if (ok) { show("report", false); status.focus(); }
});

$("escort").addEventListener("click", async () => {
  if ((await send("escort"))?.ok !== true) { // ne jamais promettre de venir si ça n'a pas marché
    charle.mood("sad");
    say("Oups, je n'arrive pas à venir avec toi.", "Tu peux faire demi-tour, ou y aller seul en restant prudent.");
    show("escort", false);
    return $("say").focus();
  }
  await send("allow");
  setState("clear"); // Charle est content de venir
  say("Super, je viens avec toi !", "Je serai toujours là, en haut à droite. Appuie sur moi si un truc te paraît bizarre.");
  show("actions", false);
  show("findings", false);
  show("why", false);
  show("escort-actions");
  $("say").focus();
});
$("go").addEventListener("click", () => location.replace(original));

// --- Analyse de près, sur demande ----------------------------------------------------------
// Ce que le serveur regarde vraiment, dans l'ordre.
const LOOKING = [
  "J'ouvre le site, loin de ton iPhone.",
  "Je vérifie le cadenas et les redirections.",
  "Je regarde depuis quand il existe.",
  "Je cherche de faux formulaires.",
  "Je vérifie qu'il n'imite pas une marque.",
];
const FAILED = {
  offline: "Pas de réseau, je ne peux pas regarder.",
  timeout: "Le site ne répond pas. Réessaie plus tard.",
  rateLimited: "J'ai beaucoup regardé d'un coup. Réessaie dans quelques minutes.",
};

$("look").addEventListener("click", async () => {
  show("look", false);
  show("look-note", false);
  show("continue", false);
  main.dataset.busy = "true";
  charle.mood("thinking");
  const started = Date.now();
  const tick = () => {
    const s = Math.round((Date.now() - started) / 1000);
    say("Je regarde de près…", LOOKING[Math.min(Math.floor(s / 4), LOOKING.length - 1)]);
  };
  tick();
  const timer = setInterval(tick, 1000);

  const result = await send("analyze");
  clearInterval(timer);
  delete main.dataset.busy;
  show("continue", !!original);

  if (!result || typeof result.score !== "number") {
    charle.mood("sad");
    say("Ça n'a pas marché.", FAILED[result && result.error] || "Réessaie plus tard.");
    $("look").textContent = "Réessayer";
    show("look");
    return;
  }
  const verdicts = {
    malicious: ["C'est confirmé, c'est un piège.", "danger"],
    suspicious: ["J'ai trouvé des trucs louches.", "warn"],
    safe: ["Je n'ai rien vu de grave.", "warn"],
  };
  const [title, state] = verdicts[result.verdict] || ["Voilà ce que j'ai vu.", "warn"];
  say(title, result.verdict === "safe" ? "Reste prudent quand même : il était dans ma liste." : "");
  setState(state);
  mid(state === "warn");
  $("score").textContent = String(result.score);
  const list = $("reasons");
  list.textContent = "";
  for (const s of (result.signals || []).slice(0, 3)) {
    const li = document.createElement("li");
    li.dataset.tone = s.severity === "good" ? "good" : (s.severity === "info" ? "info" : "bad");
    li.textContent = s.title;
    list.append(li);
  }
  show("why", false);
  show("findings");
  $("say").focus();
});

verify();
