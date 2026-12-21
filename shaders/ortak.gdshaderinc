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
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}
float gurultu(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(karma(i), karma(i + vec2(1, 0)), f.x), mix(karma(i + vec2(0, 1)), karma(i + vec2(1, 1)), f.x), f.y);
}
float bayer(vec2 p) {
	ivec2 q = ivec2(p) % 4;
	const float m[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return (m[q.y * 4 + q.x] + 0.5) / 16.0;
}
