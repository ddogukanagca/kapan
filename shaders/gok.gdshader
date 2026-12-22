shader_type sky;
#include "res://shaders/ortak.gdshaderinc"
uniform vec3 ust : source_color = vec3(0.13, 0.38, 0.70);
uniform vec3 orta : source_color = vec3(0.47, 0.70, 0.87);
uniform vec3 ufuk : source_color = vec3(0.95, 0.90, 0.81);
uniform vec3 alt : source_color = vec3(0.66, 0.77, 0.84);

float bulut(vec2 q) {
	return gurultu(q * 1.6) * 0.55 + gurultu(q * 3.7) * 0.3 + (ayrinti > 0.5 ? gurultu(q * 8.0) : 0.5) * 0.15;
}

void sky() {
	float y = EYEDIR.y;
	float s = max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0);
	vec3 c = mix(ufuk, orta, smoothstep(-0.02, 0.22, y));
	c = mix(c, ust, smoothstep(0.12, 0.85, y));
	c = mix(c, alt, smoothstep(0.0, -0.22, y));
	if (!AT_CUBEMAP_PASS) {
		if (y > 0.02) {
			vec2 p = EYEDIR.xz / (y + 0.18) * 1.5 + vec2(TIME * 0.004, 0.0);
			vec2 q = floor(p * 44.0) / 44.0;
			float n = bulut(q);
			float k = smoothstep(0.54, 0.62, n) * smoothstep(0.02, 0.2, y);
			// güneşe bakan kenar parlak, bulutun içi ve altı serin gölgeli
			float g = smoothstep(0.58, 0.8, n);
			if (ayrinti > 0.5 && k > 0.0) {
				vec2 i = q + LIGHT0_DIRECTION.xz * 0.10;
				g = clamp((gurultu(i * 1.6) * 0.6 + gurultu(i * 3.7) * 0.4 - 0.47) * 3.2, 0.0, 1.0);
			}
			vec3 b = mix(vec3(1.0, 0.98, 0.94), vec3(0.66, 0.74, 0.86), g);
			c = mix(c, b, k * 0.92);
		} else if (ayrinti > 0.5 && y < -0.03) {
			// ufkun altı: bulut denizi (yüksekteki seçim adasından görünür)
			vec2 q = floor(EYEDIR.xz / (0.12 - y) * 22.0) / 22.0 + vec2(TIME * 0.01, 0.0);
			float n = gurultu(q * 1.3) * 0.6 + gurultu(q * 3.1) * 0.4;
			c = mix(c, mix(vec3(0.52, 0.66, 0.80), vec3(0.95, 0.95, 0.94), smoothstep(0.35, 0.7, n)), smoothstep(-0.03, -0.25, y) * 0.75);
		}
		if (ayrinti > 0.5 && abs(y - 0.04) < 0.10) {
			// uzak sıradağlar: iki silüet, uzaktaki daha soluk
			vec2 d = normalize(EYEDIR.xz);
			float py = floor(y * 420.0) / 420.0;
			d = floor(d * 210.0) / 210.0;
			float h2 = gurultu(d * 5.0 + 20.0) * 0.095 + gurultu(d * 17.0) * 0.022 - 0.005;
			float h1 = gurultu(d * 7.0 + 50.0) * 0.060 + gurultu(d * 23.0) * 0.018 - 0.018;
			float in_ = smoothstep(-0.06, 0.01, y);
			c = mix(c, vec3(0.56, 0.68, 0.80), step(py, h2) * 0.55 * in_);
			c = mix(c, vec3(0.38, 0.53, 0.66), step(py, h1) * 0.60 * in_);
		}
	}
	c += vec3(1.0, 0.75, 0.45) * (pow(s, 260.0) * 0.9 + pow(s, 12.0) * 0.20);
	if (s > 0.9988) c = vec3(3.2, 2.7, 1.9);
	COLOR = c;
}
