shader_type spatial;
render_mode diffuse_burley, specular_disabled;
// Bütün katı malzemeler bu tek gölgelendiricidedir. Tarayıcı her gölgelendiriciyi ayrı ayrı
// ve yavaş derlediği için tek dosya, ilk açılışı belirgin biçimde kısaltır.
// tur: 0 voksel, 1 karakter, 2 yapı, 3 ada zemini, 4 harita zemini, 5 çimen, 6 düz renk (parçacık)
#include "res://shaders/ortak.gdshaderinc"
// karakter aydınlatması: tarayıcının çizicisi koyuları bastırdığı için orada daha çok açılır
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
#define ACMA 1.6
#define TABAN vec3(0.045, 0.045, 0.05)
#define ISIMA 0.45
#else
#define ACMA 1.3
#define TABAN vec3(0.006)
#define ISIMA 0.16
#endif
uniform int tur = 0;
uniform float ruzgar = 0.0;
uniform vec4 renk : source_color = vec4(1.0);
uniform float isik = 0.0;
uniform float cim_uzak = 48.0;
uniform sampler2DArray dokular : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform highp sampler2D yukseklik : filter_nearest, repeat_disable;
uniform sampler2D zemin : filter_linear, repeat_disable;
instance uniform float parlama = 0.0;
instance uniform float gizli = 0.0;
instance uniform vec4 boya : source_color = vec4(1.0);
instance uniform vec4 hale : source_color = vec4(0.0);
varying vec3 dp;
varying vec3 dn;
varying flat vec3 rk;
varying float yk;
varying float uzk;           // kameraya uzaklık
varying vec4 ton;            // zemin ve çimen: geniş renk + bulut gölgesi; ağaç: x yaprak tonu
const int N = 385;
float hh(ivec2 p) { return texelFetch(yukseklik, clamp(p, ivec2(0), ivec2(N - 1)), 0).r; }

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	yk = 0.0;
	rk = vec3(UV2.x, 0.0, 0.0);
	ton = vec4(1.0);
	if (tur == 4) {
		ivec2 p = ivec2(round(w.xz)) + N / 2;
		VERTEX.y += hh(p);
		w.y = VERTEX.y;
		NORMAL = normalize(vec3(hh(p - ivec2(1, 0)) - hh(p + ivec2(1, 0)), 2.0, hh(p - ivec2(0, 1)) - hh(p + ivec2(0, 1))));
		ton = vec4(cayir(w.xz), bulut_golgesi(w.xz));
	} else if (tur == 3) {
		ton = vec4(cayir(w.xz), 1.0);
	} else if (tur == 5) {
		yk = VERTEX.y / 0.42;
		rk = INSTANCE_CUSTOM.rgb;
		ton = vec4(cayir(w.xz), bulut_golgesi(w.xz) * (INSTANCE_CUSTOM.a > 0.5 ? -1.0 : 1.0));
		VERTEX.y *= smoothstep(cim_uzak, cim_uzak * 0.7, distance(w.xz, CAMERA_POSITION_WORLD.xz));
		VERTEX.x += (sin(TIME * 1.8 + w.x * 0.6 + w.z * 0.4) * 0.07 + 0.03) * yk * yk;
	} else if (ruzgar > 0.0) {
		ton.x = gurultu(w.xz * 0.05 + 3.0);
		float h = max(VERTEX.y - 1.0, 0.0);
		VERTEX.x += sin(TIME * 1.4 + w.x * 0.35 + w.y * 0.4) * h * ruzgar;
		VERTEX.z += cos(TIME * 1.1 + w.z * 0.4) * h * ruzgar * 0.7;
	}
	dp = w;
	dn = NORMAL;
	uzk = distance(w, CAMERA_POSITION_WORLD);
}

// dokuların ortalama rengi
const vec3 CIMEN = vec3(0.123, 0.284, 0.068);
const vec3 KAYA = vec3(0.244, 0.216, 0.188);

vec3 al(float sira, vec2 uv) {
	return textureGrad(dokular, vec3(yumusak_piksel(uv, vec2(128.0)), sira), dFdx(uv), dFdy(uv)).rgb;
}

// Türevi dışarıdan alır: koşul içinde güvenle okunur.
vec3 alt(float sira, vec2 uv, vec2 dx, vec2 dy) {
	vec2 p = uv * 128.0;
	vec2 s = floor(p + 0.5);
	return textureGrad(dokular, vec3((s + clamp((p - s) / max((abs(dx) + abs(dy)) * 128.0, vec2(1e-5)), -0.5, 0.5)) / 128.0, sira), dx, dy).rgb;
}

// k: yol, kaya, kum
vec3 zemin_rengi(vec3 k) {
	vec2 g = floor(dp.xz * 16.0) / 16.0;
	float n = gurultu(g * 1.7) * 0.6 + (ayrinti > 0.5 ? gurultu(g * 7.0) : 0.5) * 0.4 - 0.5;
	vec2 u = dp.xz * 0.5;
	vec2 ux = dFdx(u);
	vec2 uy = dFdy(u);
	vec3 kn = abs(normalize(dn));
	vec2 kw = (kn.y > 0.65 ? dp.xz : (kn.x > kn.z ? dp.zy : dp.xy)) * 0.5;
	vec2 kx = dFdx(kw);
	vec2 ky_ = dFdy(kw);
	// uzakta dokunun tekrar eden deseni düz ortalamasına karışır
	float uz = smoothstep(25.0, 110.0, uzk) * 0.85;
	vec3 c = mix(alt(5.0, u, ux, uy), CIMEN, uz) * ton.rgb;
	float yol = smoothstep(0.47, 0.53, k.r + n * 0.55);
	float kum = smoothstep(0.47, 0.53, k.b + n * 0.4);
	if (yol > 0.0) c = mix(c, alt(6.0, u, ux, uy), yol);
	if (kum > 0.0) c = mix(c, alt(7.0, u, ux, uy), kum);
	float kg = smoothstep(0.46, 0.54, k.g + n * 0.45);
	if (kg > 0.0) {
		// kaya: yatay katmanlar, yukarı doğru açılan renk, düzlüklerde yosun, doruklarda kar
		float y = floor(dp.y * 8.0) / 8.0 + ton.g * 3.0 + n;
		float kat = ayrinti > 0.5 ? gurultu(vec2(y * 0.55, 3.0)) * 0.65 + gurultu(vec2(y * 1.9, 9.0)) * 0.35 : 0.5;
		vec3 ky = mix(alt(8.0, kw, kx, ky_), KAYA, uz) * mix(vec3(0.78, 0.86, 1.04), vec3(1.26, 1.22, 1.14), smoothstep(0.2, 0.8, kat));
		ky = mix(ky, CIMEN * ton.rgb * 0.8, smoothstep(0.80, 0.86, kn.y + n * 0.16) * smoothstep(34.0, 22.0, dp.y + n * 8.0));
		ky = mix(ky, vec3(0.80, 0.86, 0.95), smoothstep(0.70, 0.76, kn.y + n * 0.2) * smoothstep(35.0, 38.0, dp.y + n * 9.0));
		c = mix(c, ky, kg);
	}
	return c * ton.a;
}

void fragment() {
	ROUGHNESS = 0.94;
	// gökten gelen ışık: yukarı bakan yüz açık, aşağı bakan koyu
	float goge = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y * 0.5 + 0.5;
	AO = mix(0.55, 1.0, goge);
	if (tur == 2) {
		ALBEDO = al(rk.x, UV * 0.5) * dogrusal(COLOR.rgb);
	} else if (tur == 3) {
		ALBEDO = zemin_rengi(COLOR.rgb);
	} else if (tur == 4) {
		vec2 z = texture(zemin, (dp.xz + float(N) * 0.5) / float(N)).rg;
		vec3 n = normalize(dn);
		float egim = length(n.xz) / max(n.y, 0.05);
		ALBEDO = zemin_rengi(vec3(z.r, max(smoothstep(0.62, 0.95, egim), smoothstep(150.0, 164.0, length(dp.xz)) * 0.9), z.g));
	} else if (tur == 5) {
		float y = floor(yk * 6.0) / 6.0;
		ALBEDO = CIMEN * ton.rgb * mix(0.98, 1.85, y);
		if (ton.a < 0.0) {
			if (yk > 0.52) ALBEDO = dogrusal(rk);
		} else {
			ALBEDO *= rk * 2.0;
		}
		ALBEDO *= abs(ton.a);
		AO = mix(0.8, 1.0, y);
		NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	} else if (tur == 6) {
		ALBEDO = renk.rgb * COLOR.rgb * (1.0 - min(isik, 1.0));
		EMISSION = renk.rgb * COLOR.rgb * isik;
	} else {
		// karakterde köşe karartması çok hafif: renkleri uzaktan seçilsin
		vec3 c = dogrusal(COLOR.rgb) * mix(tur == 1 ? 0.86 : 0.55, 1.0, clamp(COLOR.a, 0.0, 1.0));
		if (ruzgar > 0.0 && c.g > c.r * 1.15) c *= mix(vec3(0.72, 0.92, 0.86), vec3(1.45, 1.08, 0.60), ton.x);
		if (tur == 1) {
			float f = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
			if (gizli > 0.0 && bayer(FRAGCOORD.xy / 2.0) < gizli - f * f * 0.25) discard;
			// koyu renkler açılır, gölgede de okunur
			// açık renkler olduğu gibi kalır, yoksa beyaz kürk dümdüz parlar
			float acik = smoothstep(0.12, 0.7, dot(c, vec3(0.3, 0.6, 0.1)));
			c = mix(c * ACMA + TABAN, c * 0.92, acik) * boya.rgb;
			AO = mix(0.88, 1.0, goge);
			float r = f * f * f;
			EMISSION = vec3(parlama * 0.9) + c * (r * 0.35 + ISIMA * (1.0 - 0.8 * smoothstep(0.12, 0.7, dot(c, vec3(0.3, 0.6, 0.1))))) + vec3(0.30, 0.40, 0.52) * r * goge * (1.0 - gizli) + hale.rgb * hale.a * (r * 1.6 + 0.12);
			c = mix(c, vec3(1.0), parlama);
		}
		ALBEDO = c;
	}
}
