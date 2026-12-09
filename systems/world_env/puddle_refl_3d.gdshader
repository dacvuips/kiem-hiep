shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;

uniform sampler2D tex_albedo : source_color, filter_linear;
uniform vec4 region_uv = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 tint = vec4(0.72, 0.84, 0.98, 0.42);
uniform float flip_h = 0.0;

uniform sampler2D puddle_tex : filter_linear;
uniform vec2 puddle_center_xz = vec2(0.0, 0.0);
uniform float puddle_inv_size = 1.0;
uniform float puddle_rot = 0.0;
uniform float puddle_flip = 0.0;

varying vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 uv = UV;
	uv.y = 1.0 - uv.y;
	if (flip_h > 0.5) {
		uv.x = 1.0 - uv.x;
	}
	vec2 tex_uv = region_uv.xy + uv * region_uv.zw;
	vec4 col = texture(tex_albedo, tex_uv);

	vec2 d = world_xz - puddle_center_xz;
	float c = cos(puddle_rot);
	float s = sin(puddle_rot);
	vec2 ld = vec2(c * d.x - s * d.y, s * d.x + c * d.y);
	vec2 puv = ld * puddle_inv_size + vec2(0.5);
	if (puddle_flip > 0.5) {
		puv.x = 1.0 - puv.x;
	}
	float mask = 0.0;
	if (puv.x >= 0.0 && puv.x <= 1.0 && puv.y >= 0.0 && puv.y <= 1.0) {
		mask = smoothstep(0.08, 0.25, texture(puddle_tex, puv).a);
	}

	ALBEDO = col.rgb * tint.rgb;
	ALPHA = col.a * tint.a * mask;
}
