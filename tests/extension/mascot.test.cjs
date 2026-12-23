// Charle est dessiné une seule fois (ios/Mascot/art.mjs) : l'app et l'extension doivent en avoir la dernière version.
const { test } = require("node:test");
const { spawnSync } = require("node:child_process");
const path = require("node:path");
const assert = require("node:assert");

test("les fichiers exportés de Charle sont à jour", () => {
  const build = path.join(__dirname, "../../ios/Mascot/build.mjs");
  const { status, stderr } = spawnSync(process.execPath, [build, "--check"], { encoding: "utf8" });
  assert.strictEqual(status, 0, stderr);
});
