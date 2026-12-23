// Charle sur les pages web, injecté partout (manifest.json), en deux modes :
// - « accompagne » : site louche que la personne visite avec lui. Il reste affiché en haut à droite ;
//   appui → signaler à un humain, avec capture d'écran si la personne veut bien.
// - « surveille » (tous les autres sites) : invisible. Il n'apparaît que si la page demande la carte, le code
//   SMS, le RIB ou un mot de passe ET que le site est louche (risk.js) : c'est là que l'arnaque se joue,
//   souvent après une page qui « charge » ou qui renvoie ailleurs.
// Tout vit dans un shadow DOM fermé : le site ne peut ni le restyler ni lire ce qu'il affiche.
// Rien n'est lu ni envoyé : on regarde seulement à quoi servent les champs.
(async () => {
  if (globalThis.__charle) return; // déjà là
  globalThis.__charle = true;
  const api = typeof browser !== "undefined" ? browser : chrome;
  const Risk = globalThis.CharlesRisk;
  const send = async (message) => { try { return await api.runtime.sendMessage(message); } catch (e) { return null; } };

  const state = (await send({ type: "pageState" })) || {};
  if (state.trusted) return; // « Ce site est sûr » : Charle ne dit plus rien ici
  const escorting = state.escort === true;
  const hops = Number(state.hops) || 0;

  // L'interface n'est construite qu'à sa première apparition : sur la plupart des pages, jamais.
  let host, root, me, panel, mark, title, sub, buttons;
  function build() {
    host = document.createElement("div");
    host.id = "charle-escort";
    host.style.cssText = "all: initial; position: fixed; z-index: 2147483647; top: 0; right: 0;";
    root = host.attachShadow({ mode: "closed" });
    root.innerHTML = `
<style>
  :host { all: initial; }
  * { box-sizing: border-box; }
  .wrap { position: fixed; top: max(.75rem, env(safe-area-inset-top)); right: max(.75rem, env(safe-area-inset-right));
    font: 16px/1.4 -apple-system, system-ui, sans-serif; color: #241a1c; -webkit-text-size-adjust: 100%; }
  .me { width: 3.5rem; height: 3.5rem; padding: .2rem; border: 0; border-radius: 50%; cursor: pointer;
    background: #fffaf3; box-shadow: 0 2px 10px rgba(23, 32, 43, .25); display: grid; place-items: center; }
  .me:focus-visible, button:focus-visible { outline: 3px solid currentColor; outline-offset: 2px; }
  .me svg { width: 100%; height: 100%; overflow: visible; }
  .panel { position: absolute; top: 4.25rem; right: 0; width: min(19rem, calc(100vw - 1.5rem));
    background: #fffaf3; border-radius: 1.5rem; padding: 1.125rem 1.125rem 1rem; box-shadow: 0 8px 30px rgba(23, 32, 43, .25); }
  .panel::before { content: ""; position: absolute; top: -.5rem; right: 1.25rem; width: 1rem; height: 1rem;
    background: inherit; border-radius: .2rem; transform: rotate(45deg); }
  h2 { position: relative; margin: 0 2rem .375rem 0; font: 800 1.2rem/1.2 ui-rounded, -apple-system, system-ui, sans-serif; }
  p { position: relative; margin: 0 0 .875rem; color: #5b4d4b; }
  .btn { display: block; width: 100%; min-height: 2.875rem; margin-top: .5rem; padding: .625rem 1rem; border: 0;
    border-radius: 1rem; font: 600 1rem/1.2 -apple-system, system-ui, sans-serif; cursor: pointer;
    -webkit-tap-highlight-color: transparent; touch-action: manipulation; }
  /* Bouton tactile, comme dans l'app : la face s'enfonce sur sa tranche. */
  .primary, .secondary { margin-bottom: .8rem; box-shadow: 0 5px 0 var(--edge); }
  .primary { --edge: #07388a; background: #0b57d0; color: #fff; }
  .secondary { --edge: #9dbbe8; background: #fffaf3; color: #0b57d0; border: 1.5px solid var(--edge); }
  .primary:active, .secondary:active { box-shadow: 0 0 0 var(--edge); }
  .plain:active { opacity: .6; }
  /* Où en est l'envoi : anneau qui tourne, puis coche qui se dessine. Décoratif, le titre le dit. */
  .mark { display: block; width: 3.5rem; height: 3.5rem; margin: .25rem auto .75rem; overflow: visible; color: #17703a; }
  .mark * { fill: none; stroke-width: 4.5; stroke-linecap: round; stroke-linejoin: round; }
  .mark .disc { fill: currentColor; } .mark .tick { stroke: #fffaf3; } .mark .wave { stroke: currentColor; stroke-width: 2; opacity: 0; }
  .mark .ring { stroke: #0b57d0; stroke-dasharray: .7 .3; }
  .mark[data-tone="busy"] :not(.ring), .mark[data-tone="done"] .ring { display: none; }
  .plain { background: none; color: #5b4d4b; text-decoration: underline; text-underline-offset: .2em; min-height: 2.5rem; }
  .close { position: absolute; top: .5rem; right: .5rem; width: 2.75rem; height: 2.75rem; border: 0; border-radius: 50%;
    background: none; color: #5b4d4b; font-size: 1.4rem; cursor: pointer; }
  [hidden] { display: none !important; }
  .sr { position: absolute; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0); }
  .worried .brow-stern, .worried .mouth-flat { display: inline; }
  .worried .brow-soft, .worried .mouth-smile { display: none; }
  .worried { box-shadow: 0 0 0 3px #e8a33d, 0 2px 10px rgba(23, 32, 43, .25); }
  .or { fill: #d9622b; } .cream { fill: #fbe6cc; } .ol { stroke: #2a1414; stroke-width: 3; stroke-linejoin: round; }
  .ink { fill: #231111; } .white { fill: #fff; } .earin { fill: #5b2a1e; }
  .brow { fill: none; stroke: #4a1d12; stroke-width: 4; stroke-linecap: round; } .brow-stern, .mouth-flat { display: none; }
  .mouth { fill: none; stroke: #231111; stroke-width: 3; stroke-linecap: round; }
  @media (prefers-color-scheme: dark) {
    .wrap { color: #f6eee9; } .me, .panel { background: #302936; } p, .plain, .close { color: #c6b9c2; }
    .primary { --edge: #4a78c8; background: #8ab4ff; color: #0b1220; }
    .secondary { --edge: #586a92; background: #302936; color: #8ab4ff; }
    .mark { color: #5dd68a; } .mark .tick { stroke: #0b1220; } .mark .ring { stroke: #8ab4ff; }
    .ol { stroke: #fbe6cc; }
  }
  @media (prefers-reduced-motion: no-preference) {
    .me { animation: hello .5s ease-out; } .panel { animation: pop .18s ease-out; transform-origin: top right; }
    .me:active { transform: scale(.94); }
    .btn { transition: transform .35s cubic-bezier(.3, 2.2, .5, 1), box-shadow .35s cubic-bezier(.3, 2.2, .5, 1);
      animation: rise .4s cubic-bezier(.3, 1.5, .5, 1) backwards; }
    .btn:nth-child(2) { animation-delay: .06s; } .btn:nth-child(3) { animation-delay: .12s; } .btn:nth-child(4) { animation-delay: .18s; }
    .btn:active { transition-duration: .08s; transition-timing-function: ease-out; }
    .primary:active, .secondary:active { transform: translateY(5px); }
    .mark * { transform-origin: center; }
    .mark .ring { animation: spin .8s linear infinite; }
    .mark .disc { animation: bloom .45s cubic-bezier(.3, 1.8, .5, 1) backwards; }
    .mark .tick { stroke-dasharray: 1; animation: draw .35s ease-out .2s backwards; }
    .mark .wave { animation: wave .7s ease-out .25s; }
    .me.shake { animation: shake .6s ease-in-out 2; }
  }
  @keyframes hello { 0% { transform: scale(.4); } 70% { transform: scale(1.08); } }
  @keyframes pop { from { transform: scale(.92); } }
  @keyframes rise { from { opacity: 0; transform: translateY(12px); } }
  @keyframes spin { to { transform: rotate(360deg); } }
  @keyframes bloom { from { transform: scale(0); } }
  @keyframes draw { from { stroke-dashoffset: 1; } to { stroke-dashoffset: 0; } }
  @keyframes wave { from { opacity: .8; transform: scale(.9); } to { opacity: 0; transform: scale(1.7); } }
  @keyframes shake { 0%, 100% { transform: rotate(0); } 20% { transform: rotate(-12deg); } 40% { transform: rotate(10deg); }
    60% { transform: rotate(-6deg); } 80% { transform: rotate(4deg); } }
</style>
<div class="wrap">
  <button class="me" type="button" aria-label="Charle : signaler ce site" aria-expanded="false">
    <svg viewBox="22 24 156 112" aria-hidden="true"><g class="head"> <ellipse class="cream ol" cx="38" cy="118" rx="15" ry="11" transform="rotate(18 38 118)"/> <ellipse class="cream ol" cx="162" cy="118" rx="15" ry="11" transform="rotate(-18 162 118)"/> <g transform="rotate(-22 54 78) translate(0 78) scale(1 1.06) translate(0 -78)"> <path class="cream ol" d="M34.64 78 Q32 46.8 54 30 Q76 46.8 73.36 78 Z"/> <path class="earin" d="M45.2 74 Q44 58.4 54 50 Q64 58.4 62.8 74 Z"/> </g> <g transform="rotate(22 146 78) translate(0 78) scale(1 1.06) translate(0 -78)"> <path class="cream ol" d="M126.64 78 Q124 46.8 146 30 Q168 46.8 165.36 78 Z"/> <path class="earin" d="M137.2 74 Q136 58.4 146 50 Q156 58.4 154.8 74 Z"/> </g> <ellipse class="or ol" cx="100" cy="100" rx="66" ry="52"/> <ellipse class="cream" cx="70" cy="101" rx="23" ry="18" transform="rotate(-14 70 101)"/> <ellipse class="cream" cx="130" cy="101" rx="23" ry="18" transform="rotate(14 130 101)"/> <ellipse class="cream" cx="100" cy="120" rx="29" ry="20"/> <path class="brow brow-stern" d="M56 72.4 Q70 69.4 84 85.6"/><path class="brow brow-stern" d="M144 72.4 Q130 69.4 116 85.6"/><path class="brow brow-soft" d="M58 76 Q70 66 82 72"/><path class="brow brow-soft" d="M142 76 Q130 66 118 72"/> <g class="charle-eyes"> <ellipse class="ink" cx="71" cy="100" rx="13" ry="15"/><circle class="white" cx="75" cy="94" r="4.5"/><circle class="white" cx="67" cy="106" r="2"/> <ellipse class="ink" cx="129" cy="100" rx="13" ry="15"/><circle class="white" cx="133" cy="94" r="4.5"/><circle class="white" cx="125" cy="106" r="2"/> </g> <ellipse class="ink" cx="100" cy="111" rx="6.5" ry="4.5"/><rect class="ink" x="98.75" y="115.5" width="2.5" height="5"/> <path class="mouth mouth-flat" d="M87 122.5 Q100 122.2 113 122.5"/><path class="mouth mouth-smile" d="M87 121 Q100 133 113 121"/> </g></svg>
  </button>
  <div class="panel" role="dialog" aria-labelledby="t" hidden>
    <button class="close" type="button" aria-label="Fermer">×</button>
    <svg id="m" class="mark" viewBox="0 0 44 44" aria-hidden="true" hidden><circle class="wave" cx="22" cy="22" r="21"/><circle class="disc" cx="22" cy="22" r="22"/><path class="tick" pathLength="1" d="M14 23 L20 28.5 L30.5 16.5"/><circle class="ring" pathLength="1" cx="22" cy="22" r="18"/></svg>
    <h2 id="t" tabindex="-1"></h2>
    <p id="s"></p>
    <div id="b"></div>
  </div>
  <p class="sr" id="live" aria-live="assertive"></p>
</div>`;

    me = root.querySelector(".me");
    panel = root.querySelector(".panel");
    mark = root.getElementById("m");
    title = root.getElementById("t");
    sub = root.getElementById("s");
    buttons = root.getElementById("b");
    me.addEventListener("click", () => (panel.hidden ? menu() : close()));
    root.querySelector(".close").addEventListener("click", close);
    root.addEventListener("touchstart", () => {}, { passive: true }); // sans lui, Safari iOS ignore :active
    root.addEventListener("keydown", (e) => { if (e.key === "Escape" && !panel.hidden) close(); });
  }
  // Affiché seulement quand Charle a quelque chose à dire (tout de suite s'il accompagne).
  const appear = () => {
    if (!host) build();
    if (!host.isConnected) document.documentElement.append(host);
  };
  const frames = () => new Promise((ok) => requestAnimationFrame(() => requestAnimationFrame(() => setTimeout(ok, 120))));

  // Une « vue » = ce que dit Charle + les boutons qui y répondent.
  // tone : "busy" pendant un envoi, "done" quand il a réussi.
  function view(t, s, actions, { focus = true, tone = "" } = {}) {
    appear();
    mark.toggleAttribute("hidden", !tone);
    mark.dataset.tone = tone;
    title.textContent = t;
    sub.textContent = s;
    sub.hidden = !s;
    buttons.textContent = "";
    for (const [label, style, run] of actions) {
      const b = document.createElement("button");
      b.type = "button";
      b.className = "btn " + style;
      b.textContent = label;
      b.addEventListener("click", run);
      buttons.append(b);
    }
    panel.hidden = false;
    me.setAttribute("aria-expanded", "true");
    if (focus) title.focus();
    else root.getElementById("live").textContent = t + " " + s; // annoncé sans déplacer le curseur
  }
  let reporting = false; // de « Signaler ce site » jusqu'à la fermeture
  function close() {
    reporting = false;
    panel.hidden = true;
    me.setAttribute("aria-expanded", "false");
    me.focus();
  }

  const menu = () => view("Je suis là !", "Un truc te paraît bizarre sur ce site ?", [
    ["Signaler ce site", "primary", ask],
    ["Ce site est sûr", "secondary", trust],
    ["Plus besoin de moi", "plain", bye],
  ]);

  // « Ce site est sûr » : on demande l'accord avant d'envoyer quoi que ce soit.
  const trust = () => (reporting = true) && view("D'accord\u00a0!",
    "Tu m'autorises à l'enregistrer pour qu'un humain le vérifie\u00a0? Comme ça, je ne te dirai plus que ce site n'est pas sûr.", [
      ["Oui, vas-y", "primary", sendTrust],
      ["Non, laisse tomber", "plain", close],
    ]);

  let trustReported = false; // en cas de nouvel essai, le signalement déjà parti n'est pas renvoyé
  async function sendTrust() {
    view("J'enregistre…", "", [], { tone: "busy" });
    if (!trustReported) trustReported = (await send({ type: "reportForReview", claim: "safe" }))?.ok === true;
    if (trustReported && (await send({ type: "trust" }))?.ok) {
      trusted = true;
      observer.disconnect();
      me.classList.remove("worried");
      view("C'est noté\u00a0!", "Je ne te dirai plus rien sur ce site. Un humain va quand même vérifier.",
        [["Fermer", "secondary", () => host.remove()]], { tone: "done" });
    } else {
      view("Ça n'a pas marché.", "Je n'ai pas réussi à l'enregistrer. Réessaie dans un moment.", [
        ["Réessayer", "primary", sendTrust],
        ["Fermer", "plain", close],
      ]);
    }
  }
  const ask = () => (reporting = true) && view("Je peux prendre une capture de l'écran ?",
    "Un humain de l'équipe regardera le site. Cache d'abord tes infos perso.", [
      ["Oui, prends-la", "primary", () => report(true)],
      ["Non, envoie juste l'adresse", "secondary", () => report(false)],
    ]);

  async function report(withScreenshot) {
    let screenshot;
    if (withScreenshot) {
      host.style.visibility = "hidden"; // Charle ne doit pas être sur la photo
      await frames();
      screenshot = (await send({ type: "capture" }))?.screenshot;
      host.style.visibility = "";
    }
    view("J'envoie…", "", [], { tone: "busy" });
    const reply = await send({ type: "reportForReview", screenshot });
    if (reply?.ok) {
      view("Merci !", withScreenshot && reply.screenshot !== true
        ? "Je n'ai pas pu prendre la capture, mais j'ai envoyé l'adresse. Un humain va regarder ce site."
        : "Un humain va regarder ce site.", [["Fermer", "secondary", close]], { tone: "done" });
    } else {
      view("Ça n'a pas marché.", "Je n'ai pas réussi à l'envoyer. Réessaie dans un moment.", [
        ["Réessayer", "primary", () => report(withScreenshot)],
        ["Fermer", "plain", close],
      ]);
    }
  }

  let silenced = false; // « Plus besoin de moi » : il se tait jusqu'à la prochaine page
  async function bye() {
    silenced = true;
    observer.disconnect();
    if (escorting) await send({ type: "unescort" });
    host?.remove();
  }

  // --- Charle flaire les champs sensibles ----------------------------------------------------
  // Sur un site douteux, demander la carte bancaire, le code reçu par SMS ou le RIB est le signe classique de
  // l'arnaque.
  const started = Date.now();
  // Sans accents, en minuscules, séparateurs (card_number, cc-num, d'expiration) changés en espaces.
  const plain = (t) => (t || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase()
    .replace(/[_\-.'’]/g, " ");
  // Mots entiers seulement : « discard », « cardiologie » ou « expiration du passeport » ne déclenchent rien.
  const CARD = /\b(card ?(number|num|no|code|holder)|cardnumber|ccnum|cc ?(num|number|csc|cvv|cvc)|carte (bancaire|de credit|bleue)|numero de (la )?carte|n ?(°|o) de carte|cvv2?|cvc2?|cvn|cryptogramme|security ?code|code de securite)\b/;
  const NOT_BANK = /\b(vitale|identite|fidelite|cadeau|gift|loyalty)\b/;
  // Une date d'expiration seule ne suffit pas (passeport, abonnement…) : il faut un contexte de carte.
  const EXPIRY = /(\bmm ?\/ ?(aa|yy)\b|\bexp(iry|iration)? ?(date|mm|yy)\b|\bdate d ?expiration\b)/;
  const formAsksCard = (el) => [...(el.form || document).querySelectorAll("input")]
    .some((o) => o !== el && (/^cc-(number|csc)/.test(o.autocomplete || "") || CARD.test(describe(o))));
  const KINDS = [ // du plus grave au moins grave
    ["card", (el, t) => /^cc-(number|csc|exp)/.test(el.autocomplete || "") ||
      (CARD.test(t) && !NOT_BANK.test(t)) ||
      (EXPIRY.test(t) && (/\b(card|carte)\b/.test(t) || formAsksCard(el)))],
    ["code", (el, t) => el.autocomplete === "one-time-code" ||
      /(code (sms|recu|de validation|de confirmation|de verification)|\botp\b|one.?time)/.test(t)],
    ["iban", (el, t) => /\b(iban|bic|rib|swift)\b/.test(t)],
    ["password", (el) => el.type === "password"],
  ];
  const SAY = {
    card: ["Ouh, ça sent pas bon…", "ta carte bancaire", "Ne la donne pas si tu as un doute."],
    code: ["Ouh, attention…", "le code reçu par SMS", ""], // on ne sait pas à quoi il sert : on n'invente rien
    iban: ["Ouh, ça sent pas bon…", "ton RIB", "Ne le donne pas si tu as un doute."],
    password: ["Hmm, prudence…", "ton mot de passe", "Vérifie bien l'adresse du site avant de le taper."],
  };
  const warned = new Set();

  function describe(el) {
    const labels = el.labels ? [...el.labels].map((l) => l.textContent) : [];
    return plain([el.name, el.id, el.placeholder, el.getAttribute("aria-label"), el.title, el.autocomplete, ...labels].join(" "));
  }
  function kindOf(el) {
    if (el.type === "hidden" || el.disabled) return null;
    const t = describe(el);
    const hit = KINDS.find(([, test]) => test(el, t));
    // La visibilité (qui force la mise en page) n'est vérifiée que pour un champ sensible.
    return hit && el.getClientRects().length ? hit[0] : null;
  }
  let initial = null; // champs présents dès l'arrivée ; ceux qui apparaissent ensuite sont « tardifs »
  const judged = new Set(); // en surveillance : champs déjà jugés pas assez louches (rejugés au toucher)
  const FIELDS = "input, select, textarea";
  // roots = parties de la page à regarder : toute la page au départ, puis seulement ce qui a été ajouté ou montré.
  function scan(roots = [document]) {
    const found = new Map(); // genre -> premier champ trouvé
    for (const r of roots) {
      const fields = r.matches?.(FIELDS) ? [r] : r.querySelectorAll(FIELDS);
      for (const el of fields) {
        const k = kindOf(el);
        if (k && !found.has(k)) found.set(k, el);
      }
    }
    if (!initial) initial = new Set(found.keys());
    const kind = KINDS.map(([k]) => k).find((k) => found.has(k) && !warned.has(k) && !judged.has(k));
    if (kind) worry(kind, found.get(kind));
  }

  // Pourquoi ce site est louche, adresse et page comprises. Rien ne sort de l'iPhone.
  function suspicion(kind, el) {
    const risk = Risk ? Risk.urlRisk(location.href, { hops }) : { reasons: [] };
    const reasons = [...risk.reasons];
    const heading = document.title + " " + [...document.querySelectorAll("h1")].slice(0, 3).map((h) => h.textContent).join(" ");
    const brand = Risk && Risk.brandOnPage(heading, location.href);
    if (brand) reasons.push({ id: "brand_on_page", weight: 40, text: `La page se présente comme « ${brand} », mais ce n'est pas leur site (le vrai, c'est ${Risk.BRANDS[brand][0]}).` });
    const action = el && el.form && el.form.action;
    if (Risk && action && /^https?:/.test(action)) {
      const to = Risk.siteOf(new URL(action).hostname).site;
      if (to !== Risk.siteOf(location.hostname).site) reasons.push({ id: "form_elsewhere", weight: 15, text: `Ce que tu tapes partirait vers ${to}, pas vers ce site.` });
    }
    if (initial && !initial.has(kind)) reasons.push({ id: "late", weight: 5, text: "Il a attendu que tu sois sur la page pour te demander ça." });
    reasons.sort((a, b) => b.weight - a.weight);
    return { score: reasons.reduce((n, r) => n + r.weight, 0), reasons };
  }

  let trusted = false; // « Ce site est sûr » accepté : Charle ne dit plus rien ici
  function worry(kind, el) {
    if (trusted || silenced) return;
    let doubt = null;
    if (!escorting) { // en surveillance, on ne dérange que sur un site louche
      doubt = suspicion(kind, el);
      if (doubt.score < (Risk ? Risk.ALERT : 25)) { judged.add(kind); return; }
    }
    warned.add(kind);
    appear();
    me.classList.add("worried");
    me.classList.remove("shake");
    void me.offsetWidth; // relance la secousse
    me.classList.add("shake");
    if (reporting) return; // ne coupe pas un signalement en cours
    const [t, what, tip] = SAY[kind];
    if (doubt) {
      const why = doubt.reasons.slice(0, 2).map((r) => r.text).join(" ");
      view(t, `Ce site demande ${what}, et il me paraît louche. ${why} ${tip}`.trim(), [
        ["Je pars d'ici", "primary", leave],
        ["Signaler ce site", "secondary", ask],
        ["OK, je fais attention", "plain", close],
        ["Ce site est sûr", "plain", trust],
      ], { focus: false });
      return;
    }
    const when = Date.now() - started < 8000 ? "tout de suite " : "";
    view(t, ("Il demande " + when + what + ". " + tip).trim(), [
      ["Signaler ce site", "primary", ask],
      ["OK, je fais attention", "secondary", close],
      ["Ce site est sûr", "plain", trust],
    ], { focus: false });
  }

  // Champs ajoutés ensuite (les arnaques affichent souvent le code SMS après coup). On ne suit que les ajouts
  // d'éléments et les changements de type : pas les animations. Seuls les éléments touchés sont relus (pas
  // toute la page), au plus une fois toutes les 300 ms, et on arrête au bout d'une minute ; ensuite, le contrôle
  // au toucher d'un champ (focusin) prend le relais.
  let pending = 0;
  const touched = new Set();
  const observer = new MutationObserver((records) => {
    for (const m of records) {
      if (m.type === "attributes") touched.add(m.target);
      else for (const n of m.addedNodes) if (n.nodeType === 1 && n !== host) touched.add(n);
    }
    if (pending || !touched.size) return;
    pending = setTimeout(() => {
      pending = 0;
      const roots = [...touched].filter((n) => n.isConnected);
      touched.clear();
      if (roots.length) scan(roots);
      if (warned.size === KINDS.length) observer.disconnect();
    }, 300);
  });
  observer.observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ["type", "hidden"] });
  setTimeout(() => observer.disconnect(), 60000);
  // Un champ peut n'être reconnu qu'au moment où on le touche (libellé ajouté tard, etc.).
  document.addEventListener("focusin", (e) => {
    const k = e.target instanceof Element && e.target.matches("input, select, textarea") ? kindOf(e.target) : null;
    if (k && !warned.has(k)) worry(k, e.target);
  }, true);
  // Après des redirections, revenir en arrière ramène sur la page qui redirige… vers ici : on sort pour de bon.
  function leave() {
    if (hops === 0 && history.length > 1) history.back();
    else location.replace("about:blank");
  }

  if (escorting) appear();
  scan();
})();
