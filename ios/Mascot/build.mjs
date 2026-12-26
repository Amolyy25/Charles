// Exporte le dessin de Charle (art.mjs) : images vectorielles + repères pour l'app, charle.js pour l'extension.
// Usage : node ios/Mascot/build.mjs            (--check : échoue si un fichier exporté n'est plus à jour)
import fs from "node:fs";
import path from "node:path";
import { parts, palette, dark } from "./art.mjs";

const here = import.meta.dirname, ios = path.dirname(here);
const files = new Map(); // chemin -> contenu
const paint = (svg, color) => svg.replace(/\{(\w+)\}/g, (_, k) => { if (!palette[k]) throw new Error(`couleur inconnue : ${k}`); return color(k); });
const squeeze = (s) => s.replace(/\s*\n\s*/g, "").replace(/(\.\d*?[1-9])0+(?=\D)|\.0+(?=\D)/g, "$1").trim();
const json = (o) => JSON.stringify(o, null, 2) + "\n";

// --- App : une image par pièce, avec sa variante sombre si elle change ---------------------
const assets = path.join(ios, "Charles/Assets.xcassets/Charle");
const info = { author: "xcode", version: 1 };
files.set(path.join(assets, "Contents.json"), json({ info, properties: { "provides-namespace": true } }));
for (const [id, { box, svg }] of Object.entries(parts)) {
  const draw = (color) => `<svg xmlns="http://www.w3.org/2000/svg" width="${box[2]}" height="${box[3]}" viewBox="${box.join(" ")}">${squeeze(paint(svg, color))}</svg>\n`;
  const light = draw((k) => palette[k]), night = draw((k) => dark[k] ?? palette[k]);
  const set = path.join(assets, `${id}.imageset`);
  const images = [{ filename: `${id}.svg`, idiom: "universal" }];
  files.set(path.join(set, `${id}.svg`), light);
  if (night !== light) {
    images.push({ appearances: [{ appearance: "luminosity", value: "dark" }], filename: `${id}-dark.svg`, idiom: "universal" });
    files.set(path.join(set, `${id}-dark.svg`), night);
  }
  files.set(path.join(set, "Contents.json"), json({ images, info, properties: { "preserves-vector-representation": true } }));
}
files.set(path.join(ios, "Charles/Mascot/CharlePart.swift"), `// Généré par ios/Mascot/build.mjs : ne pas modifier à la main.
import CoreGraphics

/// Les pièces du dessin de Charle (images \`Charle/<nom>\`) et leur place dans son espace de 200 × 200.
enum CharlePart: String {
    case ${Object.keys(parts).join(", ")}

    var box: CGRect {
        switch self {
${Object.entries(parts).map(([id, { box }]) => `        case .${id}: CGRect(x: ${box[0]}, y: ${box[1]}, width: ${box[2]}, height: ${box[3]})`).join("\n")}
        }
    }
}
`);

// --- Extension : un seul script ; en sombre, les couleurs qui changent passent par des variables --------
const APP_ONLY = ["eyeSleep", "curl", "arms", "zed", "heart", "egg", "eggTop", "eggBottom", "eggInside", "nest"]; // ce que l'extension n'utilise pas
const web = Object.fromEntries(Object.entries(parts).filter(([id]) => !APP_ONLY.includes(id))
  .map(([id, { svg }]) => [id, squeeze(paint(svg, (k) => (dark[k] ? `var(--c-${k})` : palette[k]))).replace(/id="(\w+)"/g, 'id="charle-$1"').replace(/url\(#(\w+)\)/g, "url(#charle-$1)")]));
const vars = (p) => Object.keys(dark).map((k) => `--c-${k}:${p[k]}`).join(";");
const css = fs.readFileSync(path.join(here, "rig.css"), "utf8").replace(/\/\*[^]*?\*\//g, "").replace(/\s+/g, " ").replace(/ ?([{};,]) ?/g, "$1").trim();
const rig = fs.readFileSync(path.join(here, "rig.js"), "utf8")
  .replace("/*PARTS*/{}", () => JSON.stringify(web))
  .replace('/*DARK*/""', () => JSON.stringify(`.charle{${vars(palette)}}@media (prefers-color-scheme:dark){.charle{${vars({ ...palette, ...dark })}}}`))
  .replace("/*CSS*/", () => css);
files.set(path.join(ios, "CharlesSafariExtension/charle.js"), "// Généré par ios/Mascot/build.mjs : ne pas modifier à la main.\n" + rig);

// --- Écriture ou contrôle ---------------------------------------------------------------------------
const stale = [...files].filter(([f, content]) => !fs.existsSync(f) || fs.readFileSync(f, "utf8") !== content);
if (process.argv.includes("--check")) {
  if (stale.length) { console.error("À régénérer (node ios/Mascot/build.mjs) :\n" + stale.map(([f]) => path.relative(ios, f)).join("\n")); process.exit(1); }
} else {
  fs.rmSync(assets, { recursive: true, force: true });
  for (const [f, content] of files) { fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, content); }
  console.log(`${files.size} fichiers, ${stale.length} modifiés`);
}
