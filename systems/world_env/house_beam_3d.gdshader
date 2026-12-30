shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add, fog_disabled;

// Tia sáng đèn hắt xiên từ trong cửa nhà / cửa sổ rọi ra ngoài hiên & sân (MultiMeshInstance3D, blend_add).
// PlaneMesh nằm trên mặt XZ nghiêng nhẹ xuống mặt đất: UV.y = 0 sát cửa nhà, UV.y = 1 loe rộng ra ngoài sân.
// INSTANCE_CUSTOM = (phase, intensity 0..1, warmth 0..1, unused).
varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
}

void fragment() {
	float phase = v_custom.x;
	float intensity = v_custom.y;
	float warmth = v_custom.z;
	if (intensity <= 0.01) {
		discard;
	}
	float t = UV.y;   // 0 = ngay cửa nhà, 1 = cuối vệt sáng ngoài sân
	// Chùm sáng hẹp ở cửa nhà rồi loe dần thành hình thang sáng khi rọi ra ngoài
	float half_w = mix(0.18, 0.49, t);
	float dx = abs(UV.x - 0.5) / max(half_w, 0.01);
	if (dx >= 1.0) {
		discard;
	}
	float side_fade = pow(max(0.0, 1.0 - dx), 1.8);
	float axial_fade = smoothstep(0.0, 0.12, t) * pow(max(0.0, 1.0 - t), 1.75);
	float flick = 0.94 + 0.06 * sin(TIME * 4.8 + phase);
	float v = side_fade * axial_fade * intensity * flick * 0.34;
	if (v <= 0.005) {
		discard;
	}
	vec3 col = mix(vec3(1.0, 0.62, 0.22), vec3(1.0, 0.80, 0.44), (1.0 - t) * 0.7 + warmth * 0.3);
	ALBEDO = col * v;
	ALPHA = clamp(v, 0.0, 1.0);
}
