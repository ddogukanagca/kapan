shader_type sky;
#include "res://shaders/ortak.gdshaderinc"
uniform vec3 ust : source_color = vec3(0.24, 0.50, 0.72);
uniform vec3 ufuk : source_color = vec3(0.98, 0.84, 0.66);
uniform vec3 alt : source_color = vec3(0.60, 0.70, 0.72);
void sky() {
	float y = EYEDIR.y;
	vec3 c = mix(ufuk, ust, pow(clamp(y * 1.7, 0.0, 1.0), 0.55));
	c = mix(c, alt, smoothstep(0.0, -0.25, y));
	if (y > 0.02 && !AT_CUBEMAP_PASS) {
		vec2 p = EYEDIR.xz / (y + 0.18) * 1.5 + vec2(TIME * 0.004, 0.0);
		vec2 q = floor(p * 26.0) / 26.0;
		float n = gurultu(q * 1.6) * 0.55 + gurultu(q * 3.7) * 0.3 + gurultu(q * 8.0) * 0.15;
		float k = smoothstep(0.55, 0.62, n) * smoothstep(0.02, 0.2, y);
		float g = smoothstep(0.58, 0.8, n);
		c = mix(c, mix(vec3(1.0, 0.95, 0.88), vec3(0.80, 0.80, 0.84), g), k * 0.85);
	}
	float s = dot(EYEDIR, LIGHT0_DIRECTION);
	c += vec3(1.0, 0.75, 0.45) * (pow(max(s, 0.0), 260.0) * 0.9 + pow(max(s, 0.0), 12.0) * 0.18);
	if (s > 0.9988) c = vec3(3.2, 2.7, 1.9);
	COLOR = c;
}
