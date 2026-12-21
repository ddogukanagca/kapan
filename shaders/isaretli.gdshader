shader_type spatial;
render_mode unshaded, depth_test_disabled, shadows_disabled, blend_mix;
uniform vec4 renk : source_color = vec4(1.0, 0.28, 0.25, 0.75);
void fragment() {
	float r = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	ALBEDO = renk.rgb;
	ALPHA = renk.a * (0.35 + 0.65 * r);
}
