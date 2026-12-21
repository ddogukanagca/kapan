shader_type canvas_item;
#include "res://shaders/ortak.gdshaderinc"
uniform vec4 renk : source_color = vec4(0.85, 0.12, 0.12, 1.0);
uniform float guc = 0.0;
void fragment() {
	vec2 px = floor(FRAGCOORD.xy / 5.0);
	vec2 d = abs(UV - 0.5) * 2.0;
	float k = pow(max(d.x, d.y), 3.0) * 0.75 + pow(length(d) * 0.72, 4.0) * 0.6;
	float a = clamp(k * guc, 0.0, 1.0);
	COLOR = vec4(renk.rgb, step(bayer(px), a) * 0.42 + a * 0.38);
}
