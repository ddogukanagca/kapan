// 0: zayıf bilgisayar (Ayar.kalite 0), pahalı ayrıntılar atlanır. Değeri Ayar.apply verir.
global uniform float ayrinti;
// Güneşin yönü; world.gd'deki açıyla aynı olmalı.
const vec3 GUNES = vec3(-0.621, 0.616, 0.485);
// Piksel dokuyu keskin tutar ama piksel kenarlarını ekran çözünürlüğünde yumuşatır.
vec2 yumusak_piksel(vec2 uv, vec2 boy) {
	vec2 p = uv * boy;
	vec2 s = floor(p + 0.5);
	vec2 f = max(fwidth(p), vec2(1e-5));
	return (s + clamp((p - s) / f, -0.5, 0.5)) / boy;
}
vec3 dogrusal(vec3 c) {
	c = clamp(c, vec3(0.0), vec3(1.0));
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}
float karma(vec2 p) {
	// küçük çarpanlar: büyük sayılarda duyarlık kaybolup desen kırılmasın
	vec3 q = fract(p.xyx * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}
float gurultu(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;  // fract(p) tam sayı sınırında floor ile çelişip tek sütunluk kırık yapabiliyor
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(karma(i), karma(i + vec2(1, 0)), f.x), mix(karma(i + vec2(0, 1)), karma(i + vec2(1, 1)), f.x), f.y);
}
float bayer(vec2 p) {
	ivec2 q = ivec2(p) % 4;
	const float m[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return (m[q.y * 4 + q.x] + 0.5) / 16.0;
}
// Çayırın geniş renk değişimi. Zemin ve çimen aynı tonu buradan alır, böylece birbirine karışır.
vec3 cayir(vec2 p) {
	float a = smoothstep(0.25, 0.75, gurultu(p * 0.045));
	float b = gurultu(p * 0.16 + 7.0);
	return mix(vec3(0.70, 0.88, 0.80), vec3(1.06, 0.97, 0.76), a) * mix(0.84, 1.10, b);
}
// Yerde yavaşça gezen bulut gölgesi (1: açık).
float bulut_golgesi(vec2 p) {
	return mix(0.76, 1.0, smoothstep(0.62, 0.40, gurultu(p * 0.021 + vec2(TIME * 0.022, TIME * 0.009))));
}
