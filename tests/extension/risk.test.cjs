// Tests du flair local de l'extension Safari (ios/CharlesSafariExtension/risk.js) : node --test "tests/extension/*.test.cjs"
const test = require("node:test");
const assert = require("node:assert/strict");
const { urlRisk, brandOnPage, looksGenerated, ALERT } = require("../../ios/CharlesSafariExtension/risk.js");

const ids = (url, opts) => urlRisk(url, opts).reasons.map((r) => r.id);

test("sites connus et sites ordinaires : rien à signaler", () => {
  for (const url of ["https://www.google.com/search?q=x", "https://accounts.google.com/signin", "https://www.amazon.fr/gp/buy",
    "https://www.impots.gouv.fr/accueil", "https://www.ameli.fr", "https://www.lemonde.fr/article", "https://fr.wikipedia.org/wiki/Chat",
    "https://www.boulangerie-dupont.fr", "https://www.grange.fr", "https://checkout.stripe.com/pay/abc",
    "https://www.paypal.com/signin", "https://www.paypal-community.com", "https://www.lapostemobile.fr", "https://mabanque.bnpparibas/fr/connexion", "https://www.bbc.co.uk/news"]) {
    assert.equal(urlRisk(url).score, 0, url + " → " + ids(url));
  }
});

test("nom à une lettre d'une marque courte : simple soupçon, la page s'ouvre", () => {
  const r = urlRisk("https://minted.com"); // « vinted » à une lettre près, mais c'est un vrai site
  assert.equal(r.interrupt, false);
  assert.deepEqual(r.reasons.map((x) => x.id), ["typosquat"]);
});

test("sous-domaine fabriqué sur un nom qui imite Google : arrêt avant la page", () => {
  const r = urlRisk("https://gcis76dhd8kdj9.googleuser.com/");
  assert.ok(r.interrupt, JSON.stringify(r));
  assert.ok(ids("https://gcis76dhd8kdj9.googleuser.com/").includes("generated"));
});

test("page perso au nom fabriqué chez Google : on laisse passer mais on surveille", () => {
  const r = urlRisk("https://gcis76dhd8kdj9.googleusercontent.com/");
  assert.equal(r.interrupt, false);
  assert.ok(r.score >= ALERT, JSON.stringify(r)); // une demande de carte y déclenchera l'alerte
});

test("imitations de marques : arrêt avant la page", () => {
  for (const url of ["https://ameli-remboursement.info/", "https://paypal-secure.web.app/", "https://amaz0n.fr/",
    "https://www.labanqueposta1e.fr/", "https://laposte.colis-suivi.top/", "https://user@paypal.com.evil.io/",
    "http://www.credit-agricole.secure-acces.com/"]) {
    assert.ok(urlRisk(url).interrupt, url + " → " + ids(url));
  }
});

test("noms fabriqués", () => {
  for (const l of ["gcis76dhd8kdj9", "x7k2p9qz", "a1b2c3d4", "3f9a0c77e1b24d5a", "xkcdvbnmqwrt"]) assert.ok(looksGenerated(l), l);
  for (const l of ["boulangerie", "service-public", "shop2024", "covid19", "wikipedia", "mp3juices", "strengths"]) assert.ok(!looksGenerated(l), l);
});

test("redirections en chaîne", () => {
  assert.ok(ids("https://exemple.fr", { hops: 2 }).includes("redirects"));
  assert.ok(!ids("https://exemple.fr", { hops: 1 }).includes("redirects"));
});

test("marque revendiquée par la page", () => {
  assert.equal(brandOnPage("Ameli - Mon remboursement", "https://remb-sante.xyz/"), "ameli");
  assert.equal(brandOnPage("Connexion à La Poste", "https://suivi-colis.fr/"), "laposte");
  assert.equal(brandOnPage("Ameli - Mon compte", "https://www.ameli.fr/"), null);
  assert.equal(brandOnPage("Microsoft 365", "https://abc.web.app/"), "microsoft");
  assert.equal(brandOnPage("Ma boutique", "https://boutique.fr/"), null);
});

test("lettres déguisées d'un autre alphabet (homographes) : arrêt avant la page", () => {
  for (const url of ["https://pаypal.com/signin", "https://аmazon.fr/"]) { // « а » cyrillique
    assert.ok(urlRisk(url).interrupt, url + " → " + ids(url));
    assert.ok(!ids(url).includes("hyphens"), "le « xn-- » ne compte pas comme des tirets");
  }
  assert.equal(urlRisk("https://café.fr/").interrupt, false); // un accent n'est pas une imitation
});

test("page déposée dans un espace de stockage en ligne : surveillée", () => {
  for (const url of ["https://storage.googleapis.com/bucket-x7k2/ameli/index.html",
    "https://firebasestorage.googleapis.com/v0/b/x/o/login.html", "https://s3.eu-west-3.amazonaws.com/b/p.html"]) {
    assert.ok(urlRisk(url).score >= ALERT, url + " → " + ids(url));
  }
});

test("réseau local (box, NAS, imprimante) : jamais jugé", () => {
  for (const url of ["http://192.168.1.254/login", "http://10.0.0.1/", "http://box.local/", "http://localhost:8080/", "http://[::1]/"]) {
    assert.equal(urlRisk(url).score, 0, url + " → " + ids(url));
  }
});

test("faux webmail déposé chez Oracle, email de la cible dans le « # » : arrêt avant la page", () => {
  const target = Buffer.from("jean.dupont@example.com").toString("base64");
  const url = "https://objectstorage.us-ashburn-1.oraclecloud.com/n/abc123/b/bucket-20261130-1539/o/Eindex.html#" + target;
  const r = urlRisk(url);
  assert.ok(r.interrupt, JSON.stringify(r));
  assert.deepEqual(r.reasons.map((x) => x.id).sort(), ["hidden_email", "storage_page"]);
  assert.ok(ids("https://example.org/connexion#jean.dupont@example.com").includes("hidden_email")); // en clair aussi
});

test("email dans les paramètres : en clair rien, encodé soupçon léger", () => {
  assert.equal(urlRisk("https://www.lemonde.fr/desinscription?email=jean.dupont@example.com").score, 0);
  const coded = Buffer.from("jean.dupont@example.com").toString("base64");
  const r = urlRisk("https://news.example.org/u?e=" + coded);
  assert.deepEqual(r.reasons.map((x) => x.id), ["hidden_email"]);
  assert.equal(r.interrupt, false);
  assert.ok(!ids("https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PLx0sYbCqOb8TBPRdmBHs5Iftvv9TPboYG").includes("hidden_email"));
});
