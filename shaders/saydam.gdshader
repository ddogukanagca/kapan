shader_type spatial;
render_mode unshaded, cull_disabled, blend_premul_alpha, shadows_disabled, depth_draw_never, fog_disabled;
// Bütün saydam malzemeler. Saydamlığı 0, rengi dolu olan piksel toplanır (ışık huzmesi gibi).
// tur: 0 su, 1 daralan alan, 2 pus, 3 ışınlanma halkası, 4 düz renk, 5 ışık huzmesi
#include "res://shaders/ortak.gdshaderinc"
uniform int tur = 4;
uniform vec4 renk : source_color = vec4(1.0);
uniform float yaricap = 100.0;
uniform highp sampler2D yukseklik : filter_nearest, repeat_disable;  // yalnız su: kıyı ve derinlik
instance uniform float ac = 1.0;
varying vec3 dp;
varying float uz;
void vertex() {
	if (tur == 2) {
		vec3 c = MODEL_MATRIX[3].xyz + vec3(sin(TIME * 0.12 + MODEL_MATRIX[3].z) * 2.0, 0.0, cos(TIME * 0.09 + MODEL_MATRIX[3].x) * 2.0);
		dp = c + INV_VIEW_MATRIX[0].xyz * VERTEX.x + vec3(0.0, 1.0, 0.0) * VERTEX.y;
	} else {
		dp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	}
	uz = length(dp - CAMERA_POSITION_WORLD);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(dp, 1.0);
}
float zemin_y(vec2 p) {
	p += 192.0;
	ivec2 i = ivec2(floor(p));
	vec2 f = p - floor(p);
	return mix(mix(texelFetch(yukseklik, i, 0).r, texelFetch(yukseklik, i + ivec2(1, 0), 0).r, f.x),
		mix(texelFetch(yukseklik, i + ivec2(0, 1), 0).r, texelFetch(yukseklik, i + ivec2(1, 1), 0).r, f.x), f.y);
}
void fragment() {
	vec3 c = renk.rgb;
	float a = renk.a * ac;
	float topla = 0.0;
	if (tur == 0) {
		vec2 g = floor(dp.xz * 8.0) / 8.0;
		float p = gurultu(g * 0.9 + vec2(TIME * 0.25, TIME * 0.1));
		float q = gurultu(g * 1.7 - vec2(TIME * 0.2, -TIME * 0.17));
		float k = smoothstep(0.03, 0.0, abs(p - q) - 0.015);
		// kıyıda sığ ve açık turkuaz, ortada derin; sıyırarak bakınca gökyüzünü yansıtır
		float der = clamp((dp.y - zemin_y(g)) / 1.35, 0.0, 1.0);
		vec3 v = normalize(CAMERA_POSITION_WORLD - dp);
		vec3 n = normalize(vec3((p - 0.5) * 0.30, 1.0, (q - 0.5) * 0.30));
		float fr = pow(1.0 - clamp(dot(v, n), 0.0, 1.0), 3.0);
		vec3 yan = reflect(-v, n);
		c = mix(vec3(0.13, 0.50, 0.46), vec3(0.02, 0.18, 0.28), smoothstep(0.05, 0.95, der + (p - 0.5) * 0.25));
		c = mix(c, vec3(0.50, 0.80, 0.76), k * 0.42 * (1.0 - fr * 0.7));
		c = mix(c, mix(vec3(0.66, 0.74, 0.76), vec3(0.16, 0.38, 0.60), clamp(yan.y * 1.6, 0.0, 1.0)), 0.06 + fr * 0.66);
		c += vec3(1.0, 0.86, 0.62) * step(0.55, pow(max(dot(yan, GUNES), 0.0), 60.0)) * 1.1;
		float kopuk = step(der, 0.07 + 0.05 * sin(TIME * 0.9 + q * 7.0)) + step(abs(der - 0.24 - 0.06 * sin(TIME * 0.6 + p * 5.0)), 0.012) * 0.6;
		c = mix(c, vec3(0.90, 0.96, 0.94), min(kopuk, 1.0) * 0.8);
		a = max(mix(0.58, 0.94, der), max(fr, kopuk * 0.85));
	} else if (tur == 1) {
		vec2 p = floor(vec2(UV.x * 6.2831 * yaricap, dp.y) * 3.0) / 3.0;
		float n = gurultu(p * 0.5 + vec2(0.0, -TIME * 1.1)) * 0.6 + gurultu(p * 1.6 + vec2(TIME * 0.3, -TIME * 2.0)) * 0.4;
		float y = clamp(1.0 - dp.y / 42.0, 0.0, 1.0);
		c = mix(vec3(0.34, 0.11, 0.71), vec3(1.0, 0.85, 1.0), smoothstep(0.7, 0.85, n));
		a = (0.10 + smoothstep(0.45, 0.72, n + y * 0.25 - 0.1) * 0.42) * y * y;
	} else if (tur == 2) {
		vec2 p = floor(UV * vec2(68.0, 28.0)) / vec2(68.0, 28.0);
		vec2 d = (p - 0.5) * 2.0;
		float n = gurultu(p * vec2(6.0, 3.0) + vec2(TIME * 0.05, 0.0)) * 0.7 + gurultu(p * vec2(15.0, 7.0)) * 0.3;
		c = vec3(0.60, 0.67, 0.65);
		a = clamp(1.0 - dot(d, d), 0.0, 1.0) * smoothstep(0.25, 0.75, n + 0.15) * 0.42 * smoothstep(1.5, 9.0, uz);
	} else if (tur == 3) {
		vec2 p = floor(vec2(UV.x * 40.0, UV.y * 60.0 + TIME * 26.0));
		c = vec3(1.0, 0.98, 0.92);
		a = (UV.y * UV.y * 0.75 + step(0.62, karma(p * 0.13 + 3.0)) * UV.y * 0.5) * ac;
		topla = 1.0;
	} else if (tur == 5) {
		topla = 1.0;
	}
	ALBEDO = c * clamp(a, 0.0, 4.0);
	ALPHA = clamp(a, 0.0, 1.0) * (1.0 - topla);
}
