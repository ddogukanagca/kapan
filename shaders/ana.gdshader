shader_type spatial;
render_mode diffuse_burley, specular_disabled;
// Bütün katı malzemeler bu tek gölgelendiricidedir. Tarayıcı her gölgelendiriciyi ayrı ayrı
// ve yavaş derlediği için tek dosya, ilk açılışı belirgin biçimde kısaltır.
// tur: 0 voksel, 1 karakter, 2 yapı, 3 ada zemini, 4 harita zemini, 5 çimen, 6 düz renk (parçacık)
#include "res://shaders/ortak.gdshaderinc"
uniform int tur = 0;
uniform float ruzgar = 0.0;
uniform vec4 renk : source_color = vec4(1.0);
uniform float isik = 0.0;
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
const int N = 385;
float hh(ivec2 p) { return texelFetch(yukseklik, clamp(p, ivec2(0), ivec2(N - 1)), 0).r; }

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	yk = 0.0;
	rk = vec3(UV2.x, 0.0, 0.0);
	if (tur == 4) {
		ivec2 p = ivec2(round(w.xz)) + N / 2;
		VERTEX.y += hh(p);
		w.y = VERTEX.y;
		NORMAL = normalize(vec3(hh(p - ivec2(1, 0)) - hh(p + ivec2(1, 0)), 2.0, hh(p - ivec2(0, 1)) - hh(p + ivec2(0, 1))));
	} else if (tur == 5) {
		yk = VERTEX.y / 0.42;
		rk = INSTANCE_CUSTOM.rgb;
		VERTEX.x += (sin(TIME * 1.8 + w.x * 0.6 + w.z * 0.4) * 0.07 + 0.03) * yk * yk;
	} else if (ruzgar > 0.0) {
		float h = max(VERTEX.y - 1.0, 0.0);
		VERTEX.x += sin(TIME * 1.4 + w.x * 0.35 + w.y * 0.4) * h * ruzgar;
		VERTEX.z += cos(TIME * 1.1 + w.z * 0.4) * h * ruzgar * 0.7;
	}
	dp = w;
	dn = NORMAL;
}

vec3 al(float sira, vec2 uv) {
	return textureGrad(dokular, vec3(yumusak_piksel(uv, vec2(128.0)), sira), dFdx(uv), dFdy(uv)).rgb;
}

// k: yol, kaya, kum
vec3 zemin_rengi(vec3 k) {
	vec2 g = floor(dp.xz * 16.0) / 16.0;
	float n = gurultu(g * 1.7) * 0.6 + gurultu(g * 7.0) * 0.4 - 0.5;
	vec2 u = dp.xz * 0.5;
	float buyuk = gurultu(floor(dp.xz * 4.0) / 4.0 * 0.06);
	vec3 c = al(5.0, u) * mix(vec3(0.86, 0.93, 0.82), vec3(1.16, 1.06, 0.86), buyuk);
	c = mix(c, al(6.0, u), smoothstep(0.47, 0.53, k.r + n * 0.55));
	c = mix(c, al(7.0, u), smoothstep(0.47, 0.53, k.b + n * 0.4));
	vec3 kn = abs(normalize(dn));
	vec2 kw = (kn.y > 0.65 ? dp.xz : (kn.x > kn.z ? dp.zy : dp.xy)) * 0.5;
	return mix(c, al(8.0, kw), smoothstep(0.46, 0.54, k.g + n * 0.45));
}

void fragment() {
	ROUGHNESS = 0.94;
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
		ALBEDO = dogrusal(rk) * mix(0.86, 1.22, floor(yk * 5.0) / 5.0);
		NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	} else if (tur == 6) {
		ALBEDO = renk.rgb * COLOR.rgb * (1.0 - min(isik, 1.0));
		EMISSION = renk.rgb * COLOR.rgb * isik;
	} else {
		vec3 c = dogrusal(COLOR.rgb) * mix(0.44, 1.0, clamp(COLOR.a, 0.0, 1.0));
		if (tur == 1) {
			float f = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
			if (gizli > 0.0 && bayer(FRAGCOORD.xy / 2.0) < gizli - f * f * 0.25) discard;
			c *= boya.rgb * 1.3;
			float r = f * f * f;
			EMISSION = vec3(parlama * 0.9) + c * (r * 0.35 + 0.1) + hale.rgb * hale.a * (r * 1.6 + 0.12);
			c = mix(c, vec3(1.0), parlama);
		}
		ALBEDO = c;
	}
}
