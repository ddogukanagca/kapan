// Tarayıcı ölçümü ve ekran görüntüsü: node tests/web.mjs <adres> <saniye> <yavaslatma> <cikti on eki>
// Görünmez Chrome'u ekran kartıyla açar; pencere kapansa da tam hızda çalışır.
import { createRequire } from 'module';
import path from 'path';
import { fileURLToPath } from 'url';
const kok = path.dirname(fileURLToPath(import.meta.url));
const { chromium } = createRequire(path.join(kok, '../../araclar/playwright-mcp/package.json'))('playwright-core');
const [, , adres, sn = '40', yavas = '1', on = ''] = process.argv;
const b = await chromium.launch({ channel: 'chrome', headless: true, args: ['--use-angle=d3d11', '--enable-gpu', '--ignore-gpu-blocklist', '--mute-audio', '--autoplay-policy=no-user-gesture-required', '--disable-frame-rate-limit'] });
const p = await b.newPage({ viewport: { width: 1280, height: 720 } });
if (process.env.KAPAN_SUNUCU) await p.addInitScript(`window.KAPAN_SUNUCU=${JSON.stringify(process.env.KAPAN_SUNUCU)}`);
const t0 = Date.now();
p.on('console', (m) => { const x = m.text(); if (!/AudioContext|^\s+at:/.test(x)) console.log(((Date.now() - t0) / 1000).toFixed(1), x.slice(0, 170)); });
p.on('pageerror', (e) => console.log('SAYFA HATASI', e.message.slice(0, 200)));
const c = await p.context().newCDPSession(p);
if (+yavas > 1) await c.send('Emulation.setCPUThrottlingRate', { rate: +yavas });
await p.goto(adres);
console.log('GPU', await p.evaluate(() => { const g = document.createElement('canvas').getContext('webgl2'); const e = g.getExtension('WEBGL_debug_renderer_info'); return g.getParameter(e.UNMASKED_RENDERER_WEBGL); }));
for (let i = 0; i < 4; i++) { await p.waitForTimeout(+sn * 250); if (on) await p.screenshot({ path: `${on}${i}.png` }); }
await b.close();
