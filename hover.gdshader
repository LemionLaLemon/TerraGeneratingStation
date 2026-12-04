shader_type spatial;
render_mode unshaded, depth_draw_never;
uniform vec4 color : source_color = vec4(0.38, 0.773, 1.0, 1.0);
void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	ALBEDO = color.rgb;
	ALPHA = clamp(0.10 + rim * 0.6, 0.0, 1.0);
}