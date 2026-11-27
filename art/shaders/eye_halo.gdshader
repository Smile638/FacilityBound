// Monster eye halo: soft additive red point, billboarded, never smaller than min_px on screen
// (so the eyes read as two red points across the whole map). Depth-tested -> walls still hide it.
// Unshaded + fog-free. Purely visual: not part of any light / visibility / detection model.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform vec4 glow_color : source_color = vec4(1.0, 0.12, 0.08, 1.0);
uniform float energy = 2.8;
uniform float halo_size = 0.09;    // world diameter (m) up close
uniform float min_px = 4.0;        // minimum on-screen diameter (pixels)
uniform float toward_cam = 0.12;   // pulled toward the camera so the eye socket does not clip it

void vertex() {
	vec4 c = MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0);
	float depth = max(-c.z, 0.05);
	float px_world = 2.0 * depth / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float s = max(halo_size, min_px * px_world);
	c.xyz += normalize(-c.xyz) * min(toward_cam, depth * 0.5);
	c.xy += VERTEX.xy * s;
	POSITION = PROJECTION_MATRIX * c;
}

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float a = clamp(1.0 - d, 0.0, 1.0);
	a = a * a * 0.85;
	ALBEDO = glow_color.rgb * energy * a;
}
