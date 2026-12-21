// KAPAN sunucusu: oyunun sayfasını verir ve odalardaki oyuncular arasında mesaj taşır.
// Ek paket istemez: node sunucu.js   (PORT ile kapı, LISTE=1 ile açık oda listesi)
'use strict';
const http = require('http');
const fs = require('fs');
const path = require('path');
const os = require('os');
const zlib = require('zlib');
const crypto = require('crypto');

const PORT = parseInt(process.env.PORT || '8080', 10);
const HOST = process.env.HOST || '0.0.0.0';
const LISTE = process.env.LISTE === '1';
const SITE = path.join(__dirname, 'site');
const MAX_ROOM = 20;
const MAX_ROOMS = 300;
const MAX_MSG = 64 * 1024;
const HARFLER = 'ABCDEFGHJKLMNPRSTUVYZ23456789';

// ------------------------------------------------------------------ sayfa ---
const TUR = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.wasm': 'application/wasm', '.pck': 'application/octet-stream', '.png': 'image/png', '.ico': 'image/x-icon' };
const depo = new Map(); // yol -> {ham, gz, etag, tur}

function dosya(url) {
  let p = decodeURIComponent(url.split('?')[0]);
  if (p === '/' || p === '') p = '/index.html';
  const tam = path.normalize(path.join(SITE, p));
  if (!tam.startsWith(SITE + path.sep)) return null;
  let st;
  try { st = fs.statSync(tam); } catch { return null; }
  if (!st.isFile()) return null;
  const eski = depo.get(tam);
  if (eski && eski.zaman === st.mtimeMs) return eski;
  const ham = fs.readFileSync(tam);
  const ext = path.extname(tam);
  const d = {
    ham, zaman: st.mtimeMs, tur: TUR[ext] || 'application/octet-stream',
    gz: ext === '.png' ? null : zlib.gzipSync(ham, { level: 6 }),
    etag: '"' + crypto.createHash('sha1').update(ham).digest('hex').slice(0, 16) + '"',
  };
  depo.set(tam, d);
  return d;
}

const web = http.createServer((q, r) => {
  if (q.url.startsWith('/saglik')) { r.writeHead(200, { 'Content-Type': 'text/plain' }); r.end('tamam'); return; }
  if (q.method !== 'GET' && q.method !== 'HEAD') { r.writeHead(405); r.end(); return; }
  let d = null;
  try { d = dosya(q.url); } catch { /* bozuk adres */ }
  if (!d) { r.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' }); r.end('Bulunamadı'); return; }
  const h = { 'Content-Type': d.tur, ETag: d.etag, 'Cache-Control': 'no-cache', 'X-Content-Type-Options': 'nosniff' };
  if (q.headers['if-none-match'] === d.etag) { r.writeHead(304, h); r.end(); return; }
  const gz = d.gz && /\bgzip\b/.test(q.headers['accept-encoding'] || '');
  const b = gz ? d.gz : d.ham;
  if (gz) h['Content-Encoding'] = 'gzip';
  h['Content-Length'] = b.length;
  r.writeHead(200, h);
  r.end(q.method === 'HEAD' ? undefined : b);
});

// ------------------------------------------------------------------- odalar ---
// İkili ileti: [int32 hedef][uint8 kanal][veri]. Sunucu hedefi gönderenle değiştirir.
// Hedef 0 herkes demektir. Kanal 2 (konumlar) hat tıkanınca atılabilir.
const odalar = new Map(); // kod -> {kod, ad, uye: Map(id -> baglanti), sira, macta}

function yeniKod() {
  for (;;) {
    let k = '';
    for (let i = 0; i < 5; i++) k += HARFLER[crypto.randomInt(HARFLER.length)];
    if (!odalar.has(k)) return k;
  }
}

function metin(b, o) { b.yaz(1, Buffer.from(JSON.stringify(o))); }

function komut(b, o) {
  if (o.t === 'kur' && !b.oda) {
    if (odalar.size >= MAX_ROOMS) return metin(b, { t: 'hata', m: 'Sunucu dolu, biraz sonra dene.' });
    const oda = { kod: yeniKod(), ad: String(o.ad || 'Oda').slice(0, 14), uye: new Map(), sira: 2, macta: false };
    odalar.set(oda.kod, oda);
    b.oda = oda; b.id = 1; oda.uye.set(1, b);
    metin(b, { t: 'oda', kod: oda.kod, id: 1 });
  } else if (o.t === 'gir' && !b.oda) {
    const oda = odalar.get(String(o.kod || '').toUpperCase().trim());
    if (!oda) return metin(b, { t: 'hata', m: 'Bu kodla açık bir oda yok.' });
    if (oda.uye.size >= MAX_ROOM) return metin(b, { t: 'hata', m: 'Oda dolu (20 kişi).' });
    b.oda = oda; b.id = oda.sira++; oda.uye.set(b.id, b);
    metin(b, { t: 'girdi', kod: oda.kod, id: b.id });
    metin(oda.uye.get(1), { t: 'geldi', id: b.id });
  } else if (o.t === 'durum' && b.oda && b.id === 1) {
    b.oda.macta = !!o.macta;
  } else if (o.t === 'at' && b.oda && b.id === 1) {
    const u = b.oda.uye.get(o.id);
    if (u && u !== b) u.kapat();
  } else if (o.t === 'liste') {
    const l = LISTE ? [...odalar.values()].slice(0, 20).map((x) => ({ kod: x.kod, ad: x.ad, sayi: x.uye.size, mac: x.macta })) : [];
    metin(b, { t: 'liste', acik: LISTE, odalar: l });
  }
}

// Yalnız deneme için: GECIKME=150 OYNAKLIK=100 kötü internet taklidi yapar (sıra bozulmaz).
const GECIKME = +(process.env.GECIKME || 0), OYNAKLIK = +(process.env.OYNAKLIK || 0);
function tasi(b, v) {
  if (!GECIKME) return tasiHemen(b, v);
  const t = Math.max(b.sonVaris || 0, Date.now() + GECIKME + Math.random() * OYNAKLIK);
  b.sonVaris = t;
  setTimeout(() => tasiHemen(b, v), t - Date.now());
}

function tasiHemen(b, v) {
  if (!b.oda || v.length < 5) return;
  const hedef = v.readInt32LE(0);
  const kanal = v[4];
  v.writeInt32LE(b.id, 0);
  if (b.id !== 1) { // oyuncular yalnız oda sahibine yazabilir
    const u = b.oda.uye.get(1);
    if (u) u.yaz(2, v, kanal === 2);
  } else if (hedef === 0) {
    for (const [id, u] of b.oda.uye) if (id !== 1) u.yaz(2, v, kanal === 2);
  } else {
    const u = b.oda.uye.get(hedef);
    if (u && u !== b) u.yaz(2, v, kanal === 2);
  }
}

function ayril(b) {
  const oda = b.oda;
  if (!oda) return;
  b.oda = null;
  oda.uye.delete(b.id);
  if (b.id === 1) {
    odalar.delete(oda.kod);
    for (const u of oda.uye.values()) { u.oda = null; metin(u, { t: 'kapandi' }); u.kapat(); }
  } else {
    const s = oda.uye.get(1);
    if (s) metin(s, { t: 'gitti', id: b.id });
  }
}

// --------------------------------------------------------------- WebSocket ---
class Baglanti {
  constructor(s) {
    this.s = s; this.oda = null; this.id = 0; this.canli = true; this.bitti = false;
    this.tampon = Buffer.alloc(0); this.parca = null; this.parcaTur = 0;
    this.kota = 0; this.kotaZaman = Date.now();
    s.setNoDelay(true);
    s.on('data', (d) => { try { this.oku(d); } catch { this.kapat(); } });
    s.on('close', () => this.son());
    s.on('error', () => this.son());
  }

  son() { if (this.bitti) return; this.bitti = true; hepsi.delete(this); ayril(this); }

  yaz(tur, v, atilabilir) {
    if (this.bitti || !this.s.writable) return;
    if (atilabilir && this.s.writableLength > 48 * 1024) return;
    if (this.s.writableLength > 4 * 1024 * 1024) { this.kapat(); return; }
    const n = v.length;
    let h;
    if (n < 126) { h = Buffer.from([0x80 | tur, n]); }
    else if (n < 65536) { h = Buffer.alloc(4); h[0] = 0x80 | tur; h[1] = 126; h.writeUInt16BE(n, 2); }
    else { h = Buffer.alloc(10); h[0] = 0x80 | tur; h[1] = 127; h.writeBigUInt64BE(BigInt(n), 2); }
    this.s.write(Buffer.concat([h, v]));
  }

  kapat() {
    if (this.bitti) return;
    try { this.yaz(8, Buffer.from([3, 232])); this.s.end(); } catch { /* zaten kapalı */ }
    setTimeout(() => this.s.destroy(), 1500).unref();
  }

  oku(d) {
    this.tampon = this.tampon.length ? Buffer.concat([this.tampon, d]) : d;
    for (;;) {
      const t = this.tampon;
      if (t.length < 2) return;
      const son = (t[0] & 0x80) !== 0, tur = t[0] & 15, maskeli = (t[1] & 0x80) !== 0;
      let n = t[1] & 127, o = 2;
      if (n === 126) { if (t.length < 4) return; n = t.readUInt16BE(2); o = 4; }
      else if (n === 127) { if (t.length < 10) return; n = Number(t.readBigUInt64BE(2)); o = 10; }
      if (!maskeli || n > MAX_MSG) { this.kapat(); return; }
      if (t.length < o + 4 + n) return;
      const m = t.subarray(o, o + 4);
      const v = Buffer.from(t.subarray(o + 4, o + 4 + n));
      for (let i = 0; i < n; i++) v[i] ^= m[i & 3];
      this.tampon = t.subarray(o + 4 + n);
      this.canli = true;
      if (tur === 8) { this.kapat(); return; }
      if (tur === 9) { this.yaz(10, v); continue; }
      if (tur === 10) continue;
      let veri = v, vt = tur;
      if (tur === 0) {
        if (!this.parca) { this.kapat(); return; }
        this.parca.push(v); veri = null;
        if (this.parca.reduce((a, b) => a + b.length, 0) > MAX_MSG) { this.kapat(); return; }
        if (son) { veri = Buffer.concat(this.parca); vt = this.parcaTur; this.parca = null; }
      } else if (!son) { this.parca = [v]; this.parcaTur = tur; veri = null; }
      if (!veri) continue;
      // saniyede en çok 1 MB / 900 ileti
      const an = Date.now();
      if (an - this.kotaZaman > 1000) { this.kotaZaman = an; this.kota = 0; }
      this.kota += veri.length + 1000;
      if (this.kota > 2e6) { this.kapat(); return; }
      if (vt === 1) { let j = null; try { j = JSON.parse(veri.toString('utf8')); } catch { /* yok say */ } if (j && typeof j === 'object') komut(this, j); }
      else if (vt === 2) tasi(this, veri);
    }
  }
}

const hepsi = new Set();
web.on('upgrade', (q, s) => {
  const k = q.headers['sec-websocket-key'];
  if (!k || !q.url.startsWith('/oda') || hepsi.size > 2000) { s.destroy(); return; }
  const kabul = crypto.createHash('sha1').update(k + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64');
  s.write('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ' + kabul + '\r\n\r\n');
  hepsi.add(new Baglanti(s));
});
setInterval(() => {
  for (const b of hepsi) {
    if (!b.canli) { b.s.destroy(); continue; }
    b.canli = false;
    b.yaz(9, Buffer.alloc(0));
  }
}, 20000).unref();

web.on('error', (e) => { console.error(e.code === 'EADDRINUSE' ? `Kapı ${PORT} dolu. Sunucu zaten açık olabilir.` : e.message); process.exit(1); });
web.listen(PORT, HOST, () => {
  console.log('KAPAN sunucusu açık. Bu pencereyi kapatırsan odalar da kapanır.\n');
  console.log(`  Bu bilgisayar : http://localhost:${PORT}`);
  if (HOST === '0.0.0.0') {
    for (const [ad, l] of Object.entries(os.networkInterfaces())) {
      for (const a of l) if (a.family === 'IPv4' && !a.internal && !a.address.startsWith('169.254.')) console.log(`  Aynı ağ       : http://${a.address}:${PORT}   (${ad})`);
    }
  }
});
