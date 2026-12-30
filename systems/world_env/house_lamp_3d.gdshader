shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add, fog_disabled;

// Ánh đèn ấm phát ra từ cửa sổ / cửa chính / lồng đèn trong nhà vào buổi chiều tối & ban đêm (MultiMeshInstance3D).
// INSTANCE_CUSTOM = (phase, intensity 0..1, warmth 0..1, aspect).
varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
	// Billboard quay mặt về camera để quầng đèn luôn tròn mịn, tự nhiên ở mọi góc nhìn 3D
	vec3 sc = vec3(
		length(MODEL_MATRIX[0].xyz),
		length(MODEL_MATRIX[1].xyz),
		length(MODEL_MATRIX[2].xyz)
	);
	MODELVIEW_MATRIX = mat4(
		vec4(sc.x, 0.0, 0.0, 0.0),
		vec4(0.0, sc.y, 0.0, 0.0),
		vec4(0.0, 0.0, sc.z, 0.0),
		MODELVIEW_MATRIX[3]
	);
}

void fragment() {
	float phase = v_custom.x;
	float intensity = v_custom.y;
	float warmth = v_custom.z;
	if (intensity <= 0.01) {
		discard;
	}
	vec2 d = UV * 2.0 - 1.0;
	float r = length(d);
	if (r >= 1.0) {
		discard;
	}
	// Nhịp chập chờn rất nhẹ như ánh đèn dầu / nến thật trong nhà cổ trang
	float flick = 0.93 + 0.07 * sin(TIME * 5.2 + phase) * cos(TIME * 2.3 + phase * 1.7);
	// Quầng đèn dầu mềm mịn tự nhiên (không tạo chấm tròn có viền sắc lơ lửng)
	float falloff = pow(max(0.0, 1.0 - r), 2.8);
	float core = exp(-r * r * 6.5) * 0.42;
	float glow = (core + falloff * 0.52) * intensity * flick;
	vec3 outer_col = mix(vec3(1.0, 0.56, 0.16), vec3(1.0, 0.68, 0.24), warmth);
	vec3 core_col = vec3(1.0, 0.90, 0.64);
	vec3 col = mix(outer_col, core_col, clamp(core * 1.4, 0.0, 1.0));
	ALBEDO = col * glow;
	ALPHA = clamp(glow, 0.0, 1.0);
}
