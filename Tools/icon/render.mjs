// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

// App-icon drafts as SVG -> 1024 PNG + a comparison sheet at store sizes.
//   Install the Node playwright package and Chrome, then: node Tools/icon/render.mjs
import { createRequire } from "module";
import fs from "fs";
import path from "path";
import { fileURLToPath } from "url";
const { chromium } = createRequire(import.meta.url)("playwright");
const here = path.dirname(fileURLToPath(import.meta.url));
const out = path.resolve(here, "../../build/icon");
fs.mkdirSync(out, { recursive: true });

const LIME = "#B8FF33", INK = "#0A0C07";
// Spin bike, facing right: flywheel front, saddle back. Strokes only, round caps.
// Rider on a spin bike - the universal gym "indoor cycling" sign, own drawing.
// body = rider colour, frame = bike colour (same in most variants).
const rider = (body, frame = body, w = 54) => `
 <g fill="none" stroke="${frame}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round">
  <path d="M196 850 H 424"/><path d="M576 850 H 824"/>          <!-- feet -->
  <path d="M318 850 L 350 524"/><path d="M262 508 H 418"/>       <!-- seat post + saddle -->
  <path d="M700 700 L 628 432"/><path d="M628 432 H 736"/> <!-- column + bar -->
 </g>
 <g fill="none" stroke="${body}" stroke-width="${w + 10}" stroke-linecap="round" stroke-linejoin="round">
  <path d="M360 470 L 560 328"/>                                  <!-- torso -->
  <path d="M560 328 L 706 432"/>                                  <!-- arm -->
  <path d="M360 470 L 524 590 L 470 720"/>                        <!-- leg -->
 </g>
 <circle cx="614" cy="222" r="72" fill="${body}"/>`;
const fly = (c, w = 50, r = 118) => `<circle cx="700" cy="700" r="${r}" fill="none" stroke="${c}" stroke-width="${w}"/>
 <circle cx="700" cy="700" r="34" fill="${c}"/>`;
const waves = (c) => `<g fill="none" stroke="${c}" stroke-width="40" stroke-linecap="round">
  <path d="M806 250 a 110 110 0 0 1 0 140" transform="rotate(-38 806 320)"/>
  <path d="M852 196 a 180 180 0 0 1 0 240" transform="rotate(-38 852 316)"/></g>`;

const variants = {
  "1_dunkel": `<defs><radialGradient id="g" cx="50%" cy="56%" r="60%"><stop offset="0" stop-color="#3a5a12"/><stop offset=".55" stop-color="#151a10"/><stop offset="1" stop-color="${INK}"/></radialGradient></defs><rect width="1024" height="1024" fill="url(#g)"/><!--ART-->${rider(LIME)}${fly(LIME, 48, 112)}${waves(LIME)}`,
  "2_lime": `<defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#CCFF5C"/><stop offset="1" stop-color="#9BE01A"/></linearGradient></defs>
    <rect width="1024" height="1024" fill="url(#g)"/><!--ART-->${rider(INK)}${fly(INK, 48, 112)}${waves(INK)}`,
  "3_ring": `<defs><radialGradient id="g" cx="50%" cy="56%" r="60%"><stop offset="0" stop-color="#263a0c"/><stop offset=".55" stop-color="#151a10"/><stop offset="1" stop-color="${INK}"/></radialGradient></defs><rect width="1024" height="1024" fill="url(#g)"/><defs><linearGradient id="r" x1="0" y1="1" x2="1" y2="0"><stop offset="0" stop-color="#6FBF00"/><stop offset="1" stop-color="${LIME}"/></linearGradient></defs>
    <!--ART-->${rider("#F4F7EE")}
    <circle cx="700" cy="700" r="112" fill="none" stroke="rgba(255,255,255,.16)" stroke-width="54"/>
    <circle cx="700" cy="700" r="112" fill="none" stroke="url(#r)" stroke-width="54" stroke-linecap="round"
      stroke-dasharray="${(2 * Math.PI * 112 * 0.72).toFixed(1)} 2000" transform="rotate(130 700 700)"/>
    <circle cx="700" cy="700" r="32" fill="${LIME}"/>${waves(LIME)}`,
};
const svg = (body) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">${body.replace('<!--ART-->', '<g transform="translate(-44 12)">')}</g></svg>`;

const browser = await chromium.launch({ channel: "chrome" });
const page = await browser.newPage();
await page.setViewportSize({ width: 1024, height: 1024 });
for (const [name, body] of Object.entries(variants)) {
  fs.writeFileSync(path.join(out, `${name}.svg`), svg(body));
  await page.setContent(`<body style="margin:0">${svg(body)}</body>`);
  await page.screenshot({ path: path.join(out, `${name}.png`) });
}
// Comparison sheet: current icon + drafts at 180/120/60 px with iOS corner mask, light + dark row.
const cur = path.resolve(here, "../../PitPatBridge/Assets.xcassets/AppIcon.appiconset/icon.png");
const items = [["Aktuell", cur], ...Object.keys(variants).map((n) => [n.replace("_", " – "), path.join(out, `${n}.png`)])];
const uri = (f) => "data:image/png;base64," + fs.readFileSync(f).toString("base64");
const row = (bg, fg) => `<div style="background:${bg};color:${fg};padding:28px 36px;display:flex;gap:56px">` + items.map(([t, f]) =>
  `<div style="text-align:center"><div style="display:flex;align-items:flex-end;gap:18px">${[180, 120, 60].map((s) =>
  `<img src="${uri(f)}" style="width:${s}px;height:${s}px;border-radius:${s * 0.225}px;box-shadow:0 2px 8px rgba(0,0,0,.25)">`).join("")}</div>
  <div style="font:600 22px -apple-system;margin-top:12px">${t}</div></div>`).join("") + `</div>`;
await page.setViewportSize({ width: 1760, height: 540 });
await page.setContent(`<body style="margin:0">${row("#f2f2f7", "#111")}${row("#000", "#eee")}</body>`);
await page.screenshot({ path: path.join(out, "compare.png"), fullPage: true });
await browser.close();
console.log("ok", out);
