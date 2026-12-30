shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// Vòng nước bắn & làn sương mịn ngay dưới chân rèm nước (trên mái tầng dưới hoặc mặt đất).
// INSTANCE_CUSTOM = (phase, speed, style, alpha).
uniform float flash = 0.0;

varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
}

void fragment() {
	float phase = v_custom.x;
	float speed = v_custom.y;
	float style = v_custom.z;
	float alpha = v_custom.w;
	if (alpha <= 0.01) {
		discard;
	}
	vec2 d = UV * 2.0 - 1.0;
	float r = length(d);
	if (r > 1.0) {
		discard;
	}
	// 2 vòng gợn sóng lan ra luân phiên + vầng sương nước bắn mềm mại
	float u1 = fract(TIME * speed * 0.78 + phase);
	float u2 = fract(TIME * speed * 0.78 + phase + 0.5);
	float rad1 = mix(0.12, 0.94, u1);
	float rad2 = mix(0.12, 0.94, u2);
	float ring1 = smoothstep(0.10, 0.02, abs(r - rad1)) * (1.0 - u1);
	float ring2 = smoothstep(0.10, 0.02, abs(r - rad2)) * (1.0 - u2);
	float mist = smoothstep(0.88, 0.05, r) * (0.30 + 0.24 * sin(TIME * 12.0 + phase * 2.7)) * mix(0.55, 1.0, style);
	float a = clamp((ring1 + ring2) * 0.65 + mist * 0.58, 0.0, 1.0) * alpha * (0.72 + 0.28 * flash);
	if (a <= 0.01) {
		discard;
	}
	ALBEDO = mix(vec3(0.84, 0.91, 0.98), vec3(0.99, 0.995, 1.0), clamp(mist + flash * 0.5, 0.0, 1.0));
	ALPHA = a;
}
