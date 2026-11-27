shader_type canvas_item;
// Full-screen vignette for the survivor's first-person view. World sets strength/softness
// from res://balance/game_rules.tres (Survivor Darkness group).
uniform float strength : hint_range(0.0, 1.0) = 0.5;
uniform float softness : hint_range(0.05, 1.0) = 0.45;
uniform vec4 tint : source_color = vec4(0.0, 0.0, 0.0, 1.0);

void fragment() {
	vec2 uv = SCREEN_UV - vec2(0.5);
	uv.x *= SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	float d = length(uv);
	float v = smoothstep(0.75 - softness, 0.75, d);
	COLOR = vec4(tint.rgb, clamp(v * strength * 1.4, 0.0, 1.0));
}
