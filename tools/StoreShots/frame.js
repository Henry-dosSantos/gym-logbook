// Puts a headline over each App Store picture (needs Playwright and the Inter Display font):
//
//   node tools/StoreShots/frame.js SHOTS_DIR OUT_DIR large|medium|duoclosed|duoopen [WIDTHxHEIGHT]
//
// Reads SHOTS_DIR/<size>-<name>.png, writes OUT_DIR/<n>-<name>.png at the same size (or the one given, so the
// large pictures can fill the medium set: 1206x2622), with no transparency.
const { chromium } = require('playwright'), fs = require('fs'), path = require('path');
const [shots, out, size, canvas] = process.argv.slice(2);
const pages = [
  ['workout', 'Log a set<br>in one tap'],
  ['today', 'Today’s workout,<br>already planned'],
  ['lockscreen', 'Your rest, on<br>the Lock Screen'],
  ['chart-all', 'See every lift<br>go up'],
  ['summary', 'Finish, and see<br>what you beat'],
  ['history-day', 'Every workout,<br>one tap away'],
  ['plates', 'Know which<br>plates to load'],
];
// Per 1320 px of width: the headline's top and size, the screen's height, its corners, the room under it.
const looks = {
  phone: { top: 150, text: 128, screen: 2150, corner: 148, under: 84 },
  duoclosed: { top: 84, text: 108, screen: 1480, corner: 96, under: 60 },
  duoopen: { top: 40, text: 58, screen: 752, corner: 46, under: 36, oneLine: true },
};
(async () => {
  fs.mkdirSync(out, { recursive: true });
  const browser = await chromium.launch();
  let n = 0;
  for (const [name, title] of pages) {
    const file = path.join(shots, `${size}-${name}.png`);
    if (!fs.existsSync(file)) { console.log('missing', file); continue; }
    const png = fs.readFileSync(file);
    const [w, h] = canvas ? canvas.split('x').map(Number) : [png.readUInt32BE(16), png.readUInt32BE(20)], u = w / 1320, look = looks[size] || looks.phone;
    const page = await browser.newPage({ viewport: { width: w, height: h }, deviceScaleFactor: 1 });
    await page.setContent(`<style>
      * { margin: 0; box-sizing: border-box }
      body { width: ${w}px; height: ${h}px; background: #ecebe7; overflow: hidden; position: relative }
      h1 { position: absolute; top: ${look.top * u}px; width: 100%; text-align: center; color: #0a0a0a;
           font: 700 ${look.text * u}px/1.06 'Inter Display'; letter-spacing: -0.025em }
      .phone { position: absolute; left: 50%; bottom: ${look.under * u}px; transform: translateX(-50%);
               padding: ${look.corner * u * 0.135}px; background: #0a0a0a; border-radius: ${look.corner * u * 1.135}px;
               box-shadow: 0 ${40 * u}px ${90 * u}px rgba(0,0,0,.22) }
      img { display: block; height: ${look.screen * u}px; border-radius: ${look.corner * u}px }
    </style><h1>${look.oneLine ? title.replace('<br>', ' ') : title}</h1><div class="phone"><img src="data:image/png;base64,${png.toString('base64')}"></div>`);
    await page.evaluate(() => Promise.all([document.fonts.ready, ...[...document.images].map(i => i.decode())]));
    await page.screenshot({ path: path.join(out, `${++n}-${name}.png`) });
    await page.close();
  }
  await browser.close();
  console.log(n, 'pictures in', out);
})();
