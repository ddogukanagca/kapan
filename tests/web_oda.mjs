// İki ayrı Chrome aynı odada: node tests/web_oda.mjs <site adresi> <oda sunucusu> <mod> <saniye> [kes]
// KOD=XXXXX verilirse oda kurmaz, var olan (masaüstü) odaya tek tarayıcı girer.
// Bağlantı türünü ve gecikmeyi yazar; "kes" verilirse maç ortasında doğrudan hattı koparır.
import { createRequire } from 'module';
import path from 'path';
import { fileURLToPath } from 'url';
const { chromium } = createRequire(path.join(path.dirname(fileURLToPath(import.meta.url)), '../../araclar/playwright-mcp/package.json'))('playwright-core');
const [, , adres, sunucu, mod = 'bayrak', sn = '40', kes = ''] = process.argv;
const kayit = { ev: [], misafir: [] };
const t0 = Date.now();
async function ac(ad, ek) {
  const b = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-angle=d3d11', '--enable-gpu', '--ignore-gpu-blocklist', '--mute-audio'] });
  const p = await b.newPage({ viewport: { width: 640, height: 360 } });
  await p.addInitScript(`window.KAPAN_SUNUCU=${JSON.stringify(sunucu)};${process.env.YASAK ? 'window.KAPAN_DOGRUDAN=false;' : ''}
    window._pc=[];const E=window.RTCPeerConnection;window.RTCPeerConnection=function(...a){const p=new E(...a);window._pc.push(p);return p;};window.RTCPeerConnection.prototype=E.prototype;`);
  p.on('console', (m) => { const x = m.text(); if (!/AudioContext|^\s+at:|YUKLEME|ISITMA/.test(x)) kayit[ad].push([(Date.now() - t0) / 1000, x]); });
  p.on('pageerror', (e) => kayit[ad].push([(Date.now() - t0) / 1000, 'SAYFA HATASI ' + e.message.slice(0, 200)]));
  await p.goto(adres + ek);
  return [b, p];
}
const b1 = process.env.KOD ? null : (await ac('ev', `/?site-host&auto&log&start-at=2&bots=6&mode=${mod}&seed=4`))[0];
let kod = process.env.KOD || '';
for (let i = 0; i < 80 && !kod; i++) { await new Promise((r) => setTimeout(r, 500)); kod = (kayit.ev.map((x) => x[1]).join('\n').match(/ODA KODU (\w{5})/) || [])[1] || ''; }
const [b2, p2] = await ac('misafir', `/?oda=${kod}&auto&log`);
for (let i = 0; i < 100 && !kayit.misafir.some((x) => /^BAG/.test(x[1])); i++) await new Promise((r) => setTimeout(r, 500));
await new Promise((r) => setTimeout(r, +sn * 500));
if (kes) { console.log('hat kesiliyor', ((Date.now() - t0) / 1000).toFixed(1)); await p2.evaluate(() => window._pc.forEach((p) => p.close())); }
await new Promise((r) => setTimeout(r, +sn * 500));
await b2.close(); if (b1) await b1.close();
const sec = (l) => l.map((x) => x[1]).filter((x) => /ELEME|ENFEKTE|SKOR|TUR|TAC|PUAN|DUSTU|TAHT/.test(x));
const [a, b] = [sec(kayit.ev), sec(kayit.misafir)];
console.log(`oda ${kod}  olay ev ${a.length} misafir ${b.length}`);
const son = b.length ? b.map((x) => x.replace(/^[\d.]+ /, '')) : [];
const ev = a.map((x) => x.replace(/^[\d.]+ /, ''));
console.log('misafirde eksik ya da farkli:', son.findIndex((x, i) => x !== ev[i]));
for (const x of kayit.misafir.filter((x) => /^BAG/.test(x[1]))) console.log(x[0].toFixed(1), x[1]);
for (const n of ['ev', 'misafir']) for (const x of kayit[n]) if (/ERROR|HATA|WARN/.test(x[1])) console.log(n, x[0].toFixed(1), x[1].slice(0, 200));
