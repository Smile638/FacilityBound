shader_type spatial;
// Visible flashlight beam cone (seen by the hunter and spectators, not in the survivor's own view).
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 beam_color : source_color = vec4(1.0, 0.95, 0.8, 1.0);
uniform float intensity = 0.35;

void fragment() {
	// UV.y: 0 at the wide far end, 1 at the lamp
	float along = clamp(UV.y, 0.0, 1.0);
	float edge = abs(dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = beam_color.rgb * intensity * along * along * (0.35 + 0.65 * edge);
}
