// Charle animé, pour l'extension (blocked.html et escort.js). Modèle de charle.js : `node ios/Mascot/build.mjs`.
// - Chaque humeur est une pose : seuls translate / rotate / scale / opacity changent, en ressort (transitions CSS).
// - En pied (blocked.html), il respire en continu. En tête seule (escort.js, sur les pages des autres), rien ne
//   tourne en boucle : il cligne ou remue une oreille de temps en temps, et ne coûte rien entre deux.
// - « Réduire les animations » : poses fixes, aucune boucle, aucun minuteur utile.
globalThis.CharlesMascot = (() => {
  const P = /*PARTS*/{};
  const C = /*DARK*/"";
  const CSS = `/*CSS*/`;

  const g = (cls, inner, attr = "") => `<g class="${cls}"${attr}>${inner}</g>`;
  const mirror = (s) => `<g transform="matrix(-1 0 0 1 200 0)">${s}</g>`;
  const two = (id) => g(`c-${id} c-l`, P[id]) + g(`c-${id} c-r`, mirror(P[id]));
  const eye = (right) => {
    const side = (id) => (right ? `<g transform="scale(-1 1)">${P[id]}</g>` : P[id]);
    return g("", g(`c-eye c-${right ? "r" : "l"}`, side("eyeWhite") + g("c-pupil", P.pupil) + side("eyeRing") +
        g("c-lidStern", side("lidStern")) + g("c-lidSad", side("lidSad"))) + g("c-eyeJoy", side("eyeJoy")),
      ` transform="translate(${right ? 125 : 75} 82)"`);
  };
  const glyph = (id, cls, x, y, turn = 0) => g("", g(`c-${id} ${cls}`, P[id]), ` transform="translate(${x} ${y}) rotate(${turn})"`);
  const head = () => g("c-head", two("earSad") + two("ear") + P.face + two("blush") + eye(false) + eye(true) + two("brow") + P.nose +
    ["mouthSmile", "mouthPout", "mouthOh", "mouthJoy"].map((m) => g("c-" + m, P[m])).join("") + g("c-hair", P.hair) + glyph("tear", "", 62, 101));
  const full = () => g("c-shadow", P.shadow) + g("c-fig", g("c-tail", P.tail) + P.torso + two("leg") + head() +
    g("c-shield", P.shield) + two("mitt") + two("palm") + g("c-chin", P.chin)) +
    glyph("tick", "c-l", 91, 0, -10) + glyph("tick", "c-r", 109, 0, 16) + glyph("question", "", 180, 24, 8) +
    glyph("star", "c-l", 14, 44) + glyph("star", "c-r", 188, 58);

  const pick = (list) => list[Math.floor(Math.random() * list.length)];

  /** Crée Charle. `headOnly` : la tête seule, sans boucle, pour un petit bouton. */
  function create({ headOnly = false, mood = "idle" } = {}) {
    const box = document.createElement("div");
    box.innerHTML = `<svg class="charle${headOnly ? "" : " c-full"}" viewBox="${headOnly ? "16 6 168 122" : "0 0 200 200"}" ` +
      `aria-hidden="true" focusable="false" data-mood="${mood}"><style>${CSS}${C}</style>${headOnly ? head() : full()}</svg>`;
    const svg = box.firstChild;
    const still = matchMedia("(prefers-reduced-motion: reduce)");
    const all = (s) => [...svg.querySelectorAll(s)];
    const play = (els, frames, duration) => { for (const el of els) el.animate(frames, { duration, easing: "ease-in-out" }); };

    const blink = () => play(all(".c-eye"), { scale: ["1 1", "1.06 .06", "1 1"], offset: [0, 0.45, 1] }, 190);
    const flick = () => {
      const side = pick([-1, 1]);
      play([svg.querySelector(".c-ear" + (side < 0 ? ".c-l" : ".c-r"))],
        { transform: ["none", `rotate(${side * 9}deg)`, `rotate(${side * -3}deg)`, `rotate(${side * 6}deg)`, "none"] }, 420);
    };
    const glance = () => {
      const x = pick([-2.6, 2.6]);
      play(all(".c-pupil"), { transform: ["none", `translate(${x}px, .4px)`, `translate(${x}px, .4px)`, "none"], offset: [0, 0.12, 0.85, 1] }, 1300);
    };
    // Un seul minuteur, à intervalles irréguliers ; il s'éteint avec Charle.
    const live = () => setTimeout(() => {
      if (!svg.isConnected) return;
      if (!document.hidden && !still.matches) {
        const act = svg.dataset.mood === "idle" ? pick([blink, blink, blink, flick, glance]) : pick([blink, blink, flick]);
        act();
      }
      live();
    }, 1800 + Math.random() * 3200);
    live();

    return {
      svg,
      /** Change d'humeur : la pose suit en ressort, avec un petit rebond d'arrivée. */
      mood(next) {
        if (svg.dataset.mood === next) return;
        svg.dataset.mood = next;
        if (!still.matches) {
          play([svg.querySelector(headOnly ? ".c-head" : ".c-fig")],
            { scale: ["1 1", "1.05 .94", ".97 1.05", "1.01 .99", "1 1"], offset: [0, 0.2, 0.5, 0.78, 1] }, 520);
        }
      },
    };
  }
  return { create };
})();
