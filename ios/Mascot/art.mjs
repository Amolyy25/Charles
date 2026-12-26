// Le dessin de Charle, une seule fois. `node ios/Mascot/build.mjs` en tire les images de l'app et charle.js (extension).
// Espace de 200 × 200, pieds posés en y = 194. Chaque pièce est dessinée à sa place, prête à pivoter.
// box = [x, y, largeur, hauteur] : le cadre de la pièce, contour compris.
// mirror = aussi exportée en miroir (suffixe R) : la pièce décrite est celle de gauche à l'écran.
// at = la pièce est dessinée autour de (0, 0) et posée par l'app (yeux, pictogrammes).

export const palette = {
  line: "#21141a", orange: "#ec6c38", light: "#fb9661", warm: "#da5a2b", deep: "#c04a23", rust: "#a53a20",
  cream: "#ffecd6", shade: "#f3cfae", ear: "#6d2b27", earDeep: "#451a1b",
  body: "#452f38", bodyLight: "#5b404a", bodyDeep: "#322129", pad: "#e88f8a",
  iris: "#1b1014", glow: "#7a4230", white: "#ffffff", blush: "#ff8f7d",
  mouth: "#6a1f28", tongue: "#ff7478", gold: "#ffab30", blue: "#3b63b8", blueLight: "#6f97ea", blueDeep: "#274686",
  heart: "#f4546a", straw: "#e3b15c", strawLight: "#f7d692", strawDeep: "#b07a2e", tear: "#8cc8f5", ground: "#21141a",
};
// En sombre, seuls la fourrure foncée, les pictogrammes et l'ombre changent, pour rester lisibles sur un fond noir.
export const dark = {
  line: "#1a0e14", body: "#6b4d59", bodyLight: "#866472", bodyDeep: "#543a45",
  blue: "#6c97f0", blueLight: "#a5c1ff", blueDeep: "#4469ba", ground: "#000000",
};

const OL = `stroke="{line}" stroke-width="3.4" stroke-linejoin="round" stroke-linecap="round"`;
const ink = (w = 2.6) => `fill="none" stroke="{line}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round"`;
const flip = (s) => `<g transform="matrix(-1 0 0 1 200 0)">${s}</g>`;
const both = (s) => s + flip(s);

const HEAD = "M100 22.500C86 21.500 74 26 64.500 35C52 47 42 63 33.500 78C30.500 83.500 27 88 23.500 92L30.5 94.5L27 101L34 102.5C34 106 37 109 42 112C57 119.500 78 122.500 100 122.500C122 122.500 143 119.500 158 112C163 109 166 106 166 102.500L173 101L169.500 94.500L176.500 92C173 88 169.500 83.500 166.500 78C158 63 148 47 135.500 35C126 26 114 21.500 100 22.500Z";
const TAIL = "M66 189C50 194 30 191 22 177C14 162 19 143 34 137C48 131 63 138 70 151Z";
const EAR = "M88 40C80 28 66 17 54 12.500C46 9.500 39 13 36.500 21C33 33 32.500 49 34 64L52 76Z";
const TORSO = "M72 108C61 118 57 134 57 151C49 157 46 168 47 178C48 188 55 193.500 66 193.500H134C145 193.500 152 188 153 178C154 168 151 157 143 151C143 134 139 118 128 108Z";
const LEG = "M66 135C62 146 65 160 71 173C74 180 77 184 78 188C79 193.500 84 194.300 89 194.300C95 194.300 99 192.500 99 187C99 175 96 160 91 143C88 133 71 124 66 135Z";
const MITT = "M50 131C50 121 57 114.500 66 114.500C76 114.500 83 121 83.500 131C84 142 77 149 67.500 149C57 149 50 142 50 131Z";

// L'œuf : une seule coquille, coupée en deux par la fêlure. La moitié haute sert ensuite de chapeau au petit.
const EGG = "M100 46C130 46 156 94 156 134C156 171 131 193.500 100 193.500C69 193.500 44 171 44 134C44 94 70 46 100 46Z";
const CRACK = "L57 111L70 125L84 110L99 126L114 110L128 125L142 111L164 121";
const shell = (id, half, crack = `<g clip-path="url(#${id}Egg)"><path d="M36 121${CRACK}" ${ink(3)}/></g>`) => `
    <clipPath id="${id}Egg"><path d="${EGG}"/></clipPath><clipPath id="${id}Half"><path d="${half}"/></clipPath>
    <g clip-path="url(#${id}Half)">
      <path d="${EGG}" fill="{cream}"/>
      <g clip-path="url(#${id}Egg)">
        <path d="M128 52C150 84 158 118 146 150C134 178 108 188 70 184L84 200H170V52Z" fill="{shade}"/>
        <path d="M100 40C112 40 124 48 128 60C122 70 114 62 106 68C98 74 88 70 84 62C80 58 74 62 70 58C76 46 88 40 100 40Z" fill="{orange}"/>
        <path d="M86 52C90 49 95 48 100 48.500" fill="none" stroke="{light}" stroke-width="3" stroke-linecap="round"/>
        <ellipse cx="66" cy="96" rx="8" ry="10" transform="rotate(18 66 96)" fill="{orange}"/>
        <ellipse cx="132" cy="90" rx="6.500" ry="8.500" transform="rotate(-20 132 90)" fill="{warm}"/>
        <circle cx="104" cy="90" r="4" fill="{light}"/>
        <ellipse cx="62" cy="152" rx="9" ry="11" transform="rotate(-16 62 152)" fill="{orange}"/>
        <ellipse cx="136" cy="148" rx="10" ry="8.500" transform="rotate(-30 136 148)" fill="{warm}"/>
        <circle cx="88" cy="178" r="5.500" fill="{light}"/><circle cx="116" cy="174" r="4" fill="{orange}"/>
        <path d="M57 118C58 98 66 80 76 68" fill="none" stroke="{white}" stroke-width="5" stroke-linecap="round" opacity=".75"/>
        <path d="M55 134L55.500 130" fill="none" stroke="{white}" stroke-width="5" stroke-linecap="round" opacity=".75"/>
      </g>
      <path d="${EGG}" fill="none" ${OL}/>
    </g>
    ${crack}`;

export const parts = {
  shadow: { box: [18, 184, 164, 15], svg: `<ellipse cx="100" cy="191.500" rx="80" ry="6.500" fill="{ground}" opacity=".13"/>` },

  tail: { box: [14, 131, 60, 63], svg: `
    <clipPath id="tail"><path d="${TAIL}"/></clipPath>
    <path d="${TAIL}" fill="{orange}"/>
    <g clip-path="url(#tail)">
      <g fill="none" stroke="{rust}"><circle cx="78" cy="180" r="56" stroke-width="9.500"/><circle cx="78" cy="182" r="38" stroke-width="9"/><circle cx="80" cy="184" r="21" stroke-width="8"/></g>
      <path d="M16 172C22 190 44 192 66 184V198H14Z" fill="{line}" opacity=".16"/>
      <path d="M20.500 164C22 155 27 147 34 142.500" fill="none" stroke="{light}" stroke-width="3" stroke-linecap="round" opacity=".75"/>
      <path d="M34.500 174C36 166 40 160 45.500 156M33.500 182L33.700 179" fill="none" stroke="{light}" stroke-width="2.200" stroke-linecap="round"/>
      <path d="M30 141L33 146M44 137L45 142M56 138L55 143M27 178L31 175M40 187L42 182" fill="none" stroke="{line}" stroke-width="1.300" stroke-linecap="round" opacity=".45"/>
    </g>
    <path d="${TAIL}" fill="none" ${OL}/>` },

  torso: { box: [44, 105, 112, 91], svg: `
    <path d="${TORSO}" fill="{body}"/>
    <path d="M58 152C70 154 76 170 72 193H64C52 192 47 186 47 177C47 166 50 157 58 152Z" fill="{bodyDeep}"/>
    <path d="M142 152C130 154 124 170 128 193H136C148 192 153 186 153 177C153 166 150 157 142 152Z" fill="{bodyDeep}"/>
    <path d="M52 170C53 163 56 159 60 157M148 170C147 163 144 159 140 157" fill="none" stroke="{bodyLight}" stroke-width="2.600" stroke-linecap="round"/>
    <path d="M82 108H118C119 124 116 138 112 146L108.500 145L107 154L103 153L100 165L97 153L93 154L91.500 145L88 146C84 138 81 124 82 108Z" fill="{deep}"/>
    <path d="M82 108H118L117 128C107 133 93 133 83 128Z" fill="{rust}"/>
    <path d="M95 138L97 143M105 138L103 143M100 144V149" fill="none" stroke="{orange}" stroke-width="1.600" stroke-linecap="round"/>
    <path d="M82 178C90 184 110 184 118 178" fill="none" stroke="{bodyLight}" stroke-width="2" stroke-linecap="round" opacity=".7"/>
    <path d="M57 188L57.500 192M63 187.500V192.500M137 187.500V192.500M143 188L142.500 192" ${ink(2)}/>
    <path d="${TORSO}" fill="none" ${OL}/>` },

  leg: { mirror: true, box: [60, 125, 42, 72], svg: `
    <path d="${LEG}" fill="{body}"/>
    <path d="M91 143C96 160 99 175 99 187C99 192.500 95 194.300 89 194.300C93 176 91 158 84 140Z" fill="{bodyDeep}"/>
    <path d="M70 139C69 147 71 156 74 163" fill="none" stroke="{bodyLight}" stroke-width="3" stroke-linecap="round"/>
    <path d="M77 169L78 172" fill="none" stroke="{bodyLight}" stroke-width="2.400" stroke-linecap="round"/>
    <path d="M66 135C62 146 65 160 71 173C74 180 77 184 78 188C79 193.500 84 194.300 89 194.300C95 194.300 99 192.500 99 187C99 175 96 160 91 143" fill="none" ${OL}/>
    <path d="M85 186.500V193M92 186.500V193" ${ink(2.2)}/>` },

  // Patte levée, dos vers nous (elle tient, elle réfléchit) puis paume vers nous (elle fait coucou, coussinets visibles).
  mitt: { mirror: true, box: [48, 112, 38, 39], svg: `
    <path d="${MITT}" fill="{body}"/>
    <path d="M83 127C86 140 78 149 67.500 149C60 149 54 145 51.500 139C64 145 77 140 83 127Z" fill="{bodyDeep}"/>
    <path d="M55 130C55.500 125 58 121.500 61.500 120" fill="none" stroke="{bodyLight}" stroke-width="2.800" stroke-linecap="round"/>
    <path d="${MITT}" fill="none" ${OL}/>
    <path d="M61.500 115.500L62.500 121M69 115V120.500M75.500 117L74.500 122" ${ink(2.2)}/>` },
  palm: { mirror: true, box: [48, 112, 38, 39], svg: `
    <path d="${MITT}" fill="{body}"/>
    <path d="M83 127C86 140 78 149 67.500 149C60 149 54 145 51.500 139C64 145 77 140 83 127Z" fill="{bodyDeep}"/>
    <path d="${MITT}" fill="none" ${OL}/>
    <path d="M59 136C59 131 63 129 67 129C71 129 75 131 75 136C75 141 71 141.500 67 141.500C63 141.500 59 141 59 136Z" fill="{pad}"/>
    <ellipse cx="57.500" cy="127" rx="2.600" ry="3.200" transform="rotate(-28 57.500 127)" fill="{pad}"/>
    <ellipse cx="63.700" cy="122.300" rx="2.700" ry="3.400" transform="rotate(-8 63.700 122.300)" fill="{pad}"/>
    <ellipse cx="70.800" cy="122.400" rx="2.700" ry="3.400" transform="rotate(10 70.800 122.400)" fill="{pad}"/>
    <ellipse cx="76.800" cy="127.200" rx="2.600" ry="3.200" transform="rotate(28 76.800 127.200)" fill="{pad}"/>
    <path d="M62.500 133.500C63.500 131.800 65 131.300 66.500 131.300" fill="none" stroke="{white}" stroke-width="1.600" stroke-linecap="round" opacity=".6"/>` },
  // Patte au menton : coude replié.
  chin: { box: [103, 100, 44, 56], svg: `
    <path d="M107 113C107 106 113 102.500 120 103C126 103.400 130 107 133 111C141 118 145 127 144 137C143 147 137 153 129 153C122 153 118 147 119 139L118 125C111 124 107 119 107 113Z" fill="{body}"/>
    <path d="M144 134C144 147 137 153 129 153C122 153 118 147 119 139C128 144 138 142 144 134Z" fill="{bodyDeep}"/>
    <path d="M131 114C136 119 139 125 139.500 131" fill="none" stroke="{bodyLight}" stroke-width="2.800" stroke-linecap="round"/>
    <path d="M118 125C111 124 107 119 107 113C107 106 113 102.500 120 103C126 103.400 130 107 133 111C141 118 145 127 144 137C143 147 137 153 129 153C122 153 118 147 119 139" fill="none" ${OL}/>
    <path d="M113 105L115 110M120 103.500L120.500 109M118 125C122 125.500 126 124 128 121" ${ink(2.2)}/>` },

  ear: { mirror: true, box: [21, 8, 70, 80], svg: `
    <path d="${EAR}" fill="{cream}"/>
    <path d="M34 64C32.500 49 33 33 36.500 21C38 17 40 14.500 43 13C40 28 40 48 44 70Z" fill="{shade}"/>
    <path d="M52 27.500C47 26.500 45 32 44.500 38C44 48 44.500 57 47 66L78 44C70 36 60 29.500 52 27.500Z" fill="{ear}"/>
    <path d="M47 62C46 55 47 48 50 44L51 50L55 45L56 51L61 46.500L61.500 53L68 49L74 50L50 74Z" fill="{earDeep}"/>
    <path d="M51 32C49 36 48.500 40 48.500 43" fill="none" stroke="{deep}" stroke-width="2" stroke-linecap="round" opacity=".8"/>
    <path d="M60 19L62 23M66 23L67.500 27M72 28L73 31.500" fill="none" stroke="{shade}" stroke-width="1.800" stroke-linecap="round"/>
    <path d="${EAR}" fill="none" ${OL}/>
    <path d="M46 56L24.500 60L29 66.500L25.500 73L40 84Z" fill="{cream}"/><path d="M46 62L33 64L37 71L34 74L42 82Z" fill="{shade}"/>
    <path d="M46 56L24.500 60L29 66.500L25.500 73L40 84" fill="none" ${OL}/>` },
  earSad: { mirror: true, box: [10, 38, 66, 58], svg: `
    <path d="M70 42C52 43 33 52 21 66C14 74 11 83 15 88C21 95 36 93 47 87L66 72Z" fill="{orange}"/>
    <path d="M21 66C14 74 11 83 15 88C21 95 36 93 47 87L49 80L43 82L42 75L35 80L33 72L27 76L26 67Z" fill="{cream}"/>
    <path d="M47 87L66 72L64 62C56 66 50 74 47 87Z" fill="{rust}"/>
    <path d="M36 60C42 55 50 51 57 49.500" fill="none" stroke="{light}" stroke-width="2.800" stroke-linecap="round"/>
    <path d="M70 42C52 43 33 52 21 66C14 74 11 83 15 88C21 95 36 93 47 87L66 72" fill="none" ${OL}/>` },

  face: { box: [20, 19, 160, 107], svg: `
    <clipPath id="head"><path d="${HEAD}"/></clipPath>
    <path d="${HEAD}" fill="{orange}"/>
    <g clip-path="url(#head)">
      <path d="M20 96C40 112 66 114 100 114C134 114 160 112 180 96V126H20Z" fill="{deep}"/>
      ${both(`<path d="M50 99C54 87 66 92 78 99C84 104 80 118 74 120L56 118C50 112 48 106 50 99Z" fill="{warm}"/>
      <path d="M59 80C45 82 33 88 22 91L30.500 94.500L27 101L34 102.500C36 110 48 116 63 119C55 113 50.500 106 51 98C51.500 91 54 85 59 80Z" fill="{cream}"/>
      <path d="M22 101L34 102.500C36 110 48 116 63 119L60 124L30 114Z" fill="{shade}"/>
      <path d="M40 90L47 88M38 97L45 96.500M42 104L48 104.500" fill="none" stroke="{shade}" stroke-width="1.700" stroke-linecap="round"/>
      <path d="M61 49C64 43 69 38 74 35" fill="none" stroke="{light}" stroke-width="3.200" stroke-linecap="round"/>
      <path d="M55 58L57 55" fill="none" stroke="{light}" stroke-width="3" stroke-linecap="round"/>
      <path d="M42 77L45 73M47 80L50 75.500" fill="none" stroke="{deep}" stroke-width="1.700" stroke-linecap="round"/>`)}
      <path d="M100 84C94 84 90 87.500 87 92C82 97 70 98 69 106C68 115 84 119 100 119C116 119 132 115 131 106C130 98 118 97 113 92C110 87.500 106 84 100 84Z" fill="{cream}"/>
      <path d="M69.500 109C72 116 86 119 100 119C114 119 128 116 130.500 109C124 114.500 113 116 100 116C87 116 76 114.500 69.500 109Z" fill="{shade}"/>
      <path d="M94.500 58C97 66 97 72 95.500 78M105.500 58C103 66 103 72 104.500 78" fill="none" stroke="{deep}" stroke-width="1.600" stroke-linecap="round" opacity=".45"/>
      ${both(`<circle cx="78" cy="105" r="1" fill="{deep}"/><circle cx="82" cy="109" r="1" fill="{deep}"/><circle cx="76" cy="110" r="1" fill="{deep}"/>`)}
    </g>
    <path d="${HEAD}" fill="none" ${OL}/>` },

  hair: { box: [79, 12, 43, 31], svg: `
    <path d="M82 31C81 27 83 23 87 22.500C86 19 90 16 94 18C95 14 101 13 103 16.500C107 15 111 17 111 20.500C115 20.500 118 23.500 118.500 27C113 33 88 36 82 31Z" fill="{line}"/>
    <path d="M85 32C84 28 86 25.500 90 26C89 22 92 19.500 96 21.500C97 17.500 101 17 102.500 20.500C106 18.500 108.500 20.500 108 23.500C112 23 115 25 115.500 28C117 36 108 39 100 38C93 38 86 37 85 32Z" fill="{orange}"/>
    <path d="M94 25C96 28 99 30.500 102 32M99.500 22.500C101 25 103.500 27 106 28" fill="none" stroke="{light}" stroke-width="2.600" stroke-linecap="round"/>
    <path d="M90 26C91.500 29 93.500 31 96 32.500M108 23.500C108.500 26 110 28.500 112 30" fill="none" stroke="{deep}" stroke-width="1.700" stroke-linecap="round"/>` },

  blush: { mirror: true, box: [50, 94, 24, 16], svg: `
    <ellipse cx="62" cy="102" rx="9.500" ry="5.500" fill="{blush}" opacity=".55"/>
    <path d="M57.500 104L59.500 100M62 104.500L64 100.500" fill="none" stroke="{white}" stroke-width="1.500" stroke-linecap="round" opacity=".7"/>` },
  brow: { mirror: true, box: [62, 51, 26, 16], svg: `
    <path d="M64 63.500C64 57 71 52.500 78 53C83.500 53.500 86.500 57 86 60.500C85.500 64 81.500 63.500 78.500 62C74 60 70 60.500 67 63.500C65.500 65.500 64 65.500 64 63.500Z" fill="{cream}"/>
    <path d="M68 58.500C71 56 74 55 77 55" fill="none" stroke="{white}" stroke-width="1.500" stroke-linecap="round" opacity=".8"/>` },

  // Yeux, dessinés autour de leur centre.
  eyeWhite: { mirror: true, at: true, box: [-17, -19, 34, 38], svg: `
    <ellipse rx="14.600" ry="16.200" fill="{white}"/>
    <path d="M-14.600 0C-14.600 -10 -8 -16.200 0 -16.200C7 -16.200 13 -11 14.300 -3C9 -10 4 -12 -1 -11.500C-7 -11 -11 -6 -14.600 0Z" fill="{shade}"/>` },
  pupil: { at: true, box: [-12, -15, 24, 30], svg: `
    <radialGradient id="iris" gradientUnits="userSpaceOnUse" cx="0" cy="9" r="13"><stop offset="0" stop-color="{glow}"/><stop offset="1" stop-color="{iris}"/></radialGradient>
    <ellipse rx="11.400" ry="13.800" fill="url(#iris)"/>
    <ellipse cy="-1.500" rx="7" ry="8.500" fill="{iris}"/>
    <circle cx="3.600" cy="-6.400" r="4" fill="{white}"/><circle cx="-4.200" cy="5.600" r="1.900" fill="{white}" opacity=".9"/>
    <path d="M2 10.500C4.500 9.700 6.300 8 7.300 6" fill="none" stroke="{white}" stroke-width="1.400" stroke-linecap="round" opacity=".45"/>` },
  eyeRing: { mirror: true, at: true, box: [-17, -19, 34, 38], svg: `
    <ellipse rx="14.600" ry="16.200" ${ink(2.6)}/>
    <path d="M-14.800 -3C-14 -11.500 -8 -16.800 0 -16.800C8 -16.800 13.600 -11.500 14.600 -4C11 -11 6 -13.800 0 -13.800C-6.500 -13.800 -11.500 -10 -14.800 -3Z" fill="{line}"/>` },
  lidStern: { mirror: true, at: true, box: [-21, -21, 42, 24], svg: `
    <path d="M-18 -13C-14 -20 14 -21 17 -14L16.500 -2.500L-17 -13Z" fill="{orange}"/>
    <path d="M-17.500 -13.500C-7 -11.500 6 -7.500 16.500 -2" ${ink(4)}/>` },
  lidSad: { mirror: true, at: true, box: [-21, -22, 42, 24], svg: `
    <path d="M-18.500 -3.500C-19 -14 -10 -20 0 -20C8 -20 13 -19 14 -16C2 -14.500 -9 -10.500 -17 -2Z" fill="{orange}"/>
    <path d="M-17 -2.500C-9 -11 2 -15 13.500 -17" ${ink(3.8)}/>` },
  eyeJoy: { mirror: true, at: true, box: [-19, -12, 38, 20], svg: `
    <path d="M-15.500 4.500C-12 -5.500 -6 -9.500 0 -9.500C7 -9.500 12.500 -5 15.500 4.500C10 -1.500 5.500 -3.600 0 -3.600C-5.500 -3.600 -10 -1.500 -15.500 4.500Z" fill="{line}" stroke="{line}" stroke-width="1.800" stroke-linejoin="round"/>` },
  eyeSleep: { mirror: true, at: true, box: [-19, -8, 38, 20], svg: `
    <path d="M-15.500 -4C-10 1.500 -5.500 3.400 0 3.400C5.500 3.400 10 1.500 15.500 -4C12.500 5 7 9 0 9C-6 9 -12 5 -15.500 -4Z" fill="{line}" stroke="{line}" stroke-width="1.600" stroke-linejoin="round"/>` },

  nose: { box: [91, 86, 18, 14], svg: `
    <path d="M93.500 91C93.500 88.500 96.500 87.800 100 87.800C103.500 87.800 106.500 88.500 106.500 91C106.500 94.500 103 97 100 97C97 97 93.500 94.500 93.500 91Z" fill="{line}"/>
    <path d="M96.500 90.600C97.300 89.800 98.700 89.600 100 89.600" fill="none" stroke="{white}" stroke-width="1.500" stroke-linecap="round" opacity=".75"/>` },
  mouthSmile: { box: [87, 96, 26, 14], svg: `<path d="M100 97.500V101.500M90 101C91 106.500 98.500 106.800 100 101.500C101.500 106.800 109 106.500 110 101" ${ink(2.6)}/>` },
  mouthPout: { box: [89, 98, 22, 12], svg: `<path d="M92.500 107C94.500 101.500 105.500 101.500 107.500 107" ${ink(2.7)}/>` },
  mouthOh: { box: [92, 97, 16, 18], svg: `
    <path d="M100 99.500C104 99.500 105.500 103 105.500 106.500C105.500 110 103.500 112.800 100 112.800C96.500 112.800 94.500 110 94.500 106.500C94.500 103 96 99.500 100 99.500Z" fill="{mouth}"/>
    <path d="M96 110C97 107.500 103 107.500 104 110C103 112 101.500 112.500 100 112.500C98.500 112.500 97 112 96 110Z" fill="{tongue}"/>
    <path d="M100 99.500C104 99.500 105.500 103 105.500 106.500C105.500 110 103.500 112.800 100 112.800C96.500 112.800 94.500 110 94.500 106.500C94.500 103 96 99.500 100 99.500Z" ${ink(2.4)}/>` },
  mouthJoy: { box: [84, 96, 32, 28], svg: `
    <path d="M89.500 102C93 104.500 98 104 100 101.500C102 104 107 104.500 110.500 102C111 113 107 121 100 121C93 121 89 113 89.500 102Z" fill="{mouth}"/>
    <path d="M91.800 114.500C94 109.800 98 109.600 100 111.300C102 109.600 106 109.800 108.200 114.500C106.500 118.800 103.500 120.800 100 120.800C96.500 120.800 93.500 118.800 91.800 114.500Z" fill="{tongue}"/>
    <path d="M94.500 104.200L96 107.200L98 103.700ZM105.500 104.200L104 107.200L102 103.700Z" fill="{white}"/>
    <path d="M86.500 99.500C87.500 104.500 97.500 105.500 100 101.200C102.500 105.500 112.500 104.500 113.500 99.500M89.500 102C89 113 93 121 100 121C107 121 111 113 110.500 102" ${ink(2.6)}/>` },

  // Sommeil : enroulé dans sa queue (derrière la tête), pattes croisées (devant).
  curl: { box: [13, 128, 174, 68], svg: `
    <clipPath id="curl"><path d="M58 131C34 131 17 146 16 167C15 186 30 193.500 52 193.500H148C170 193.500 185 186 184 167C183 146 166 131 142 131Z"/></clipPath>
    <path d="M58 131C34 131 17 146 16 167C15 186 30 193.500 52 193.500H148C170 193.500 185 186 184 167C183 146 166 131 142 131Z" fill="{orange}"/>
    <g clip-path="url(#curl)">
      ${both(`<path d="M44 128C30 136 24 146 22 156L12 160V128Z" fill="{rust}"/><path d="M26 192C24 172 32 158 46 146L58 154C44 164 38 176 41 196Z" fill="{rust}"/><path d="M12 178C24 190 50 188 100 186V198H12Z" fill="{line}" opacity=".16"/><path d="M21.500 170C22 165 23.500 161 26 157" fill="none" stroke="{light}" stroke-width="3" stroke-linecap="round"/>`)}
    </g>
    <path d="M58 131C34 131 17 146 16 167C15 186 30 193.500 52 193.500H148C170 193.500 185 186 184 167C183 146 166 131 142 131Z" fill="none" ${OL}/>` },
  arms: { box: [50, 154, 100, 43], svg: `
    ${both(`<path d="M54 193.500C51 183 52 170 58 163.500C70 158.500 86 158 94 164C100 169 101 180 99 187C97 192 92 193.500 86 193.500Z" fill="{body}"/>
    <path d="M54 193.500C53 190 52.800 186 53 182C66 188 86 188 99.500 181C100 186 98 193.500 86 193.500Z" fill="{bodyDeep}"/>
    <path d="M62 168C70 164.500 80 164 87 166.500" fill="none" stroke="{bodyLight}" stroke-width="2.800" stroke-linecap="round"/>
    <path d="M58 163.500C70 158.500 86 158 94 164C100 169 101 180 99 187C97 192 92 193.500 86 193.500H54" fill="none" ${OL}/>
    <path d="M85 183C85.500 186 86.500 189 88.500 191.500M92 180.500C92 184 93 187 95 189.500" ${ink(2.2)}/>`)}` },

  shield: { box: [73, 130, 54, 63], svg: `
    <path d="M100 133C107 138.500 115 140.500 124 140.500C125.500 164 118 181 100 190C82 181 74.500 164 76 140.500C85 140.500 93 138.500 100 133Z" fill="{blue}"/>
    <path d="M100 133C107 138.500 115 140.500 124 140.500C125.500 164 118 181 100 190Z" fill="{blueDeep}"/>
    <path d="M100 139.500C105.500 143.500 111.500 145.300 118.500 145.800C118.800 163.500 113 176 100 183.500C87 176 81.200 163.500 81.500 145.800C88.500 145.300 94.500 143.500 100 139.500Z" fill="none" stroke="{blueLight}" stroke-width="2"/>
    <path d="M90 161.500L97.500 169L111 153" fill="none" stroke="{white}" stroke-width="6" stroke-linecap="round" stroke-linejoin="round"/>
    <path d="M100 133C107 138.500 115 140.500 124 140.500C125.500 164 118 181 100 190C82 181 74.500 164 76 140.500C85 140.500 93 138.500 100 133Z" fill="none" ${OL}/>` },

  egg: { box: [42, 43, 116, 153], svg: shell("whole", "M36 40V200H164V40Z", "") },
  eggTop: { box: [42, 43, 116, 86], svg: shell("top", `M36 40V121${CRACK}V40Z`) },
  eggBottom: { box: [42, 107, 116, 89], svg: shell("bottom", `M36 200V121${CRACK}V200Z`) },
  // L'intérieur de la coquille, derrière le petit.
  eggInside: { box: [44, 98, 112, 44], svg: `<ellipse cx="100" cy="120" rx="54" ry="20" fill="{earDeep}"/>` },
  // Le nid de paille, posé devant : il cache les pieds.
  nest: { box: [16, 152, 168, 47], svg: `
    <path d="M22 162C40 176 70 180 100 180C130 180 160 176 178 162C182 182 164 196.500 100 196.500C36 196.500 18 182 22 162Z" fill="{straw}" ${OL}/>
    <path d="M30 175C54 186 84 188 108 186M44 185C78 193.500 128 193 156 184M116 185.500C138 185 160 180 171 173" fill="none" stroke="{strawDeep}" stroke-width="2.600" stroke-linecap="round"/>
    <path d="M36 172.500C56 180 74 182.500 92 183M124 182C140 181 154 178 165 173M70 190.500C90 193 112 193 126 191.500" fill="none" stroke="{strawLight}" stroke-width="2.600" stroke-linecap="round"/>
    <path d="M30 168L18.500 156M48 177L38 187M166 170L181 155M150 178L164 190M74 180L65 192M124 179L134 190" ${ink(2.4)}/>` },

  // Pictogrammes, autour de leur centre.
  tick: { at: true, box: [-5, -9, 10, 18], svg: `<path d="M-3.800 -6.500C-3.900 -7.800 3.600 -8.300 3.700 -7L2.200 6.500C2 8 -1.500 8.200 -1.800 6.700Z" fill="{gold}" stroke="{gold}" stroke-width="1.400" stroke-linejoin="round"/>` },
  question: { at: true, box: [-12, -18, 24, 36], svg: `<path d="M-7.500 -8.500C-6.500 -15 7 -15.500 7.500 -7.500C8 -1 0.500 -1.500 0 5" fill="none" stroke="{blue}" stroke-width="6.200" stroke-linecap="round" stroke-linejoin="round"/><circle cx="-.5" cy="13.500" r="3.700" fill="{blue}"/>` },
  zed: { at: true, box: [-10, -10, 20, 20], svg: `<path d="M-5.500 -6H5.500L-5.500 6H5.500" fill="none" stroke="{blue}" stroke-width="4.800" stroke-linecap="round" stroke-linejoin="round"/>` },
  heart: { at: true, box: [-10, -10, 20, 20], svg: `<path d="M0 7.500C-10 1 -9.500 -7 -4.500 -7.300C-2 -7.400 -.5 -5.800 0 -4C.5 -5.800 2 -7.400 4.500 -7.300C9.500 -7 10 1 0 7.500Z" fill="{heart}"/><path d="M-5.300 -2.500C-5.200 -4 -4.500 -4.700 -3.500 -4.900" fill="none" stroke="{white}" stroke-width="1.700" stroke-linecap="round" opacity=".8"/>` },
  star: { at: true, box: [-9, -9, 18, 18], svg: `<path d="M0 -8C1 -2.500 2.500 -1 8 0C2.500 1 1 2.500 0 8C-1 2.500 -2.500 1 -8 0C-2.500 -1 -1 -2.500 0 -8Z" fill="{gold}"/>` },
  tear: { at: true, box: [-5, -7, 10, 14], svg: `<path d="M0 -6C2.500 -2 4 0 4 2.300C4 4.700 2.200 6 0 6C-2.200 6 -4 4.700 -4 2.300C-4 0 -2.500 -2 0 -6Z" fill="{tear}"/><path d="M-1.700 2.800C-1.600 3.700 -1 4.200 -.2 4.300" fill="none" stroke="{white}" stroke-width="1.200" stroke-linecap="round"/>` },
};
