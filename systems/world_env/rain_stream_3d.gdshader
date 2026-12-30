shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// Rèm nước mưa chảy dày từ mép mái ngói nhiều tầng & tán cây (MultiMeshInstance3D, 1 draw call).
// Mỗi instance vẽ 2 sợi nước siêu mảnh song song lệch pha + hạt nước bám mép ngói + sương nước bắn khi chạm mái dưới/đất.
// Billboard trục Y cố định (luôn thẳng đứng theo trục Y, xoay ngang theo camera mọi góc nhìn).
// INSTANCE_CUSTOM = (phase, speed, style [0.55 tán cây / 1.0 mái nhà], alpha).
uniform float flash = 0.0;

varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
	vec3 cam_pos = INV_VIEW_MATRIX[3].xyz;
	vec3 world_base = MODEL_MATRIX[3].xyz;
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	vec3 to_cam = vec3(cam_pos.x - world_base.x, 0.0, cam_pos.z - world_base.z);
	float d = length(to_cam);
	vec3 fwd = d > 0.001 ? (to_cam / d) : vec3(0.0, 0.0, 1.0);
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), fwd));
	mat4 bb = mat4(
		vec4(right * sx, 0.0),
		vec4(0.0, sy, 0.0, 0.0),
		vec4(fwd, 0.0),
		vec4(world_base, 1.0)
	);
	MODELVIEW_MATRIX = VIEW_MATRIX * bb;
	VERTEX.y += 0.5;
}

// Tính cường độ 1 sợi nước siêu mảnh tại tâm cx với pha ph và tốc độ sp (trả vec2: x = alpha, y = độ sáng lõi)
vec2 eval_filament(float u, float y, float cx, float ph, float sp, float style, float hw) {
	float wobble = sin(y * 10.0 - TIME * sp * 4.4 + ph) * 0.012 * (0.2 + 0.8 * y);
	float dx = abs(u - cx + wobble);
	float w = hw * mix(1.05, 0.80, y);

	// Lõi sợi nước siêu mảnh liên tục (mái ngói đều & rõ hơn, tán cây mảnh & ngắt giọt nhiều hơn)
	float pulse = 0.65 + 0.35 * sin(TIME * sp * 2.1 + ph * 1.9);
	float thread = smoothstep(w, w * 0.14, dx) * mix(0.16, 0.30, style) * pulse;

	// Vệt nước trắng bạc dài trượt nhanh đứt đoạn (giống dòng nước tuôn khỏi rãnh ngói)
	float f1 = fract(y * 2.4 - TIME * sp * 1.15 + ph);
	float s1 = smoothstep(0.0, 0.18, f1) * smoothstep(0.74, 0.24, f1);
	float d1 = smoothstep(w * (1.0 + 0.32 * s1), w * 0.10, dx) * s1;

	float f2 = fract(y * 4.9 - TIME * sp * 1.65 + ph * 2.13);
	float s2 = smoothstep(0.0, 0.16, f2) * smoothstep(0.62, 0.20, f2);
	float d2 = smoothstep(w * 0.85, 0.0, dx) * s2 * 0.60;

	// Giọt nước mảnh bám lấp lánh ngay gờ mép mái (y = 0..0.14)
	float rim_b = smoothstep(0.14, 0.02, y) * smoothstep(w * 1.15, w * 0.15, dx) * (0.45 + 0.40 * sin(TIME * 6.5 + ph * 3.7)) * style;

	float core = smoothstep(w * 0.65, 0.0, dx) * clamp(s1 * 0.85 + s2 * 0.45 + rim_b * 0.5, 0.0, 1.0);
	float a = clamp(thread + d1 * 0.82 + d2 * 0.50 + rim_b * 0.45, 0.0, 1.0);
	return vec2(a, core);
}

void fragment() {
	float phase = v_custom.x;
	float speed = v_custom.y;
	float style = v_custom.z;
	float alpha = v_custom.w;
	if (alpha <= 0.01) {
		discard;
	}
	// QuadMesh: UV.y = 0 ở đỉnh (mép mái/tán cây), UV.y = 1 ở chân (mái tầng dưới / mặt đất).
	float y = UV.y;
	float hw = mix(0.036, 0.046, style);

	// 2 sợi nước mảnh song song lệch pha & lệch độ dày nhẹ để tạo hiệu ứng rèm mưa dày tự nhiên
	vec2 f_a = eval_filament(UV.x, y, 0.30, phase, speed, style, hw);
	vec2 f_b = eval_filament(UV.x, y, 0.72, phase + 2.37, speed * 0.91, style, hw * 0.86);

	float top_fade = smoothstep(0.0, 0.04, y);
	float bot_fade = smoothstep(1.0, 0.93, y);
	float stream_a = clamp(f_a.x + f_b.x * 0.88, 0.0, 1.0) * top_fade * bot_fade;
	float core = max(f_a.y, f_b.y);

	// Làn sương bọt nước trắng mịn bung lên ngay tại điểm nước đập vào mái dưới / mặt đất
	float mist_zone = smoothstep(0.76, 0.98, y) * smoothstep(1.0, 0.95, y);
	float mist_x = smoothstep(0.50, 0.08, abs(UV.x - 0.5));
	float mist_wave = 0.55 + 0.45 * sin(TIME * 11.0 + phase * 2.9 + UV.x * 6.0);
	float mist = mist_zone * mist_x * mist_wave * mix(0.24, 0.44, style);

	float a = clamp(stream_a + mist, 0.0, 1.0) * alpha;
	if (a <= 0.01) {
		discard;
	}
	// Sắc trắng bạc hơi ấm/trung tính để tự bắt ánh đèn lồng & ánh đêm của WorldLight3D
	vec3 col = mix(vec3(0.80, 0.88, 0.95), vec3(0.99, 0.995, 1.0), clamp(core * 0.82 + mist * 0.55 + flash * 0.55, 0.0, 1.0));
	ALBEDO = col;
	ALPHA = a;
}
