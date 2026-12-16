const api = typeof browser !== "undefined" ? browser : chrome;
const $ = (id) => document.getElementById(id);
const q = new URLSearchParams(location.search);
const verdict = q.get("v") === "suspicious" ? "suspicious" : "malicious";
// N'accepte qu'une vraie URL http(s) : jamais javascript:, data:, etc. (la page est ouvrable avec n'importe quel paramètre).
function safeHttpURL(raw) {
  try { const u = new URL(raw); return (u.protocol === "http:" || u.protocol === "https:") ? u.href : ""; } catch (e) { return ""; }
}
const original = safeHttpURL(q.get("u") || "");
const host = q.get("h") || "";

const SHIELD = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l7 3v5c0 5-3 8-7 10-4-2-7-5-7-10V6z"/><path d="M9 9l6 6M15 9l-6 6"/></svg>';
const TRIANGLE = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3l10 18H2z"/><path d="M12 10v5M12 18v.01"/></svg>';

$("main").dataset.verdict = verdict;
$("host").textContent = host;
$("icon").innerHTML = verdict === "malicious" ? SHIELD : TRIANGLE;
if (verdict === "malicious") {
  $("title").textContent = "Ce lien est dangereux";
  $("explain").textContent = "Charles l'a bloqué pour vous protéger : ce site est connu pour tromper les gens (hameçonnage, arnaque ou logiciel malveillant).";
  document.title = "Charles : lien dangereux";
} else {
  $("title").textContent = "Ce lien est suspect";
  $("explain").textContent = "Ce site est signalé comme douteux, ou nous n'avons pas pu le vérifier complètement. Par prudence, mieux vaut ne pas l'ouvrir.";
  document.title = "Charles : lien suspect";
}
$("title").focus(); // lecteur d'écran : annonce immédiate du titre

function goBack() {
  if (history.length > 1) history.back();
  else location.replace("about:blank");
}
$("back").addEventListener("click", goBack);
$("confirm-back").addEventListener("click", goBack);

if (!original) { $("continue").hidden = true; $("report").hidden = true; }
$("continue").addEventListener("click", () => {
  $("confirm").hidden = false;
  $("confirm-title").setAttribute("tabindex", "-1");
  $("confirm-title").focus();
});
$("confirm-go").addEventListener("click", async () => {
  if (!original) return;
  await api.runtime.sendMessage({ type: "allow", url: original });
  location.replace(original);
});

$("report").addEventListener("click", async () => {
  const status = $("report-status");
  $("report").disabled = true;
  status.textContent = "Envoi du signalement…";
  let ok = false;
  try { ok = (await api.runtime.sendMessage({ type: "report", url: original }))?.ok === true; } catch (e) {}
  status.textContent = ok ? "Merci, signalement envoyé ✓ (seule une empreinte du lien est transmise)." : "Impossible d'envoyer le signalement pour le moment. Réessayez plus tard.";
  $("report").disabled = ok;
});
