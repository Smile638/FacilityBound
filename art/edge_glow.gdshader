shader_type canvas_item;
// Hearing cue: a soft glow hugging one screen edge. 0 = top (front), 1 = right, 2 = bottom (back), 3 = left.
// Colour / opacity are driven by the HUD from res://balance/game_rules.tres (Hearing Cue group).
uniform int edge = 0;
uniform vec4 glow_color : source_color = vec4(0.85, 0.9, 1.0, 1.0);
uniform float intensity : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float d;      // 0 at the screen edge, 1 at the inner side of the band
	float along;  // 0..1 along the edge
	if (edge == 0) { d = UV.y; along = UV.x; }
	else if (edge == 2) { d = 1.0 - UV.y; along = UV.x; }
	else if (edge == 3) { d = UV.x; along = UV.y; }
	else { d = 1.0 - UV.x; along = UV.y; }
	float fall = pow(clamp(1.0 - d, 0.0, 1.0), 1.8);
	float centre = 1.0 - pow(abs(along - 0.5) * 2.0, 2.2);
	COLOR = vec4(glow_color.rgb, glow_color.a * intensity * fall * clamp(centre, 0.0, 1.0));
}
