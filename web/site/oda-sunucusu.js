// Sayfa Vercel'den açılınca odalar bu adresteki sunucuya bağlanır.
// Aynı Wi-Fi'da (SUNUCU.bat) ya da sunucunun kendi sayfasında boş kalır: odalar sayfanın geldiği yerdedir.
(function () {
  var RENDER = 'https://kapan.onrender.com';
  if (!window.KAPAN_SUNUCU) window.KAPAN_SUNUCU = /\.vercel\.app$/.test(location.hostname) ? RENDER : '';
  // ücretsiz sunucu uyuyorsa sayfa yüklenirken uyandır
  if (window.KAPAN_SUNUCU) fetch(window.KAPAN_SUNUCU + '/saglik', { mode: 'no-cors' }).catch(function () {});
})();
