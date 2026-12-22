// Sayfa Vercel'den açılınca odalar bu adresteki sunucuya bağlanır.
// Aynı Wi-Fi'da (SUNUCU.bat) ya da sunucunun kendi sayfasında boş kalır: odalar sayfanın geldiği yerdedir.
(function () {
  var RENDER = 'https://kapan.onrender.com';
  if (!window.KAPAN_SUNUCU) window.KAPAN_SUNUCU = /\.vercel\.app$/.test(location.hostname) ? RENDER : '';
  // ücretsiz sunucu uyuyorsa sayfa yüklenirken uyandır
  if (window.KAPAN_SUNUCU) fetch(window.KAPAN_SUNUCU + '/saglik', { mode: 'no-cors' }).catch(function () {});

  // Chrome fare kilitliyken ara sıra sahte büyük hareket yollar (kamera kendi kendine döner).
  // Ham fare girdisi bunu önler; desteklemeyen tarayıcı eski yolu kullanır.
  var kilit = Element.prototype.requestPointerLock;
  if (kilit) Element.prototype.requestPointerLock = function () {
    var el = this, p;
    try { p = kilit.call(el, { unadjustedMovement: true }); } catch (e) { return kilit.call(el); }
    if (p && p.catch) p.catch(function (e) { if (e && e.name === 'NotSupportedError') kilit.call(el); });
    return p;
  };

  // Kötü internette oyun dosyası yarıda kopabilir; yükleme çubuğu öyle kalmasın, sayfa yeniden denesin.
  function koptu(m) {
    if (!document.getElementById('status')) return; // oyun açıldıysa karışma
    if (!/network|fetch|load|abort/i.test(String(m || ''))) return;
    var k = 'kapan_deneme', d = JSON.parse(sessionStorage.getItem(k) || '{"n":0,"t":0}');
    if (Date.now() - d.t > 120000) d = { n: 0, t: Date.now() };
    var yazi = document.getElementById('status-notice');
    if (d.n >= 3) {
      if (yazi) { yazi.style.display = 'block'; yazi.textContent = 'Oyun indirilemedi. İnternetini kontrol edip sayfayı yenile.'; }
      return;
    }
    d.n++; sessionStorage.setItem(k, JSON.stringify(d));
    if (yazi) { yazi.style.display = 'block'; yazi.textContent = 'Bağlantı koptu, yeniden deneniyor...'; }
    setTimeout(function () { location.reload(); }, 1500);
  }
  window.addEventListener('unhandledrejection', function (e) { koptu(e.reason && (e.reason.message || e.reason)); });
  window.addEventListener('error', function (e) { koptu(e.message); });
})();
