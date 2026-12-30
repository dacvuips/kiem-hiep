shader_type spatial;
render_mode blend_mul, unshaded, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled;

// Ánh sáng thế giới CHẾ ĐỘ 3D (WorldAmbience gắn vào Camera3D của World3DView):
//   Đọc độ sâu thật (hint_depth_texture) của từng điểm ảnh (mặt đất, cỏ, nhân vật, ngựa, quái, cây, nhà...)
//   để dựng lại toạ độ 3D thật (world_pos), rồi đo khoảng cách ngang trên mặt đất world_pos.xz tới từng nguồn sáng:
//   - Mặt đất quanh người chơi (bán kính 4m = 400px): vòng tròn sáng nằm phẳng thực sự trên mặt đất.
//   - Nhân vật + ngựa + quái đứng trong bán kính 4m: toàn thân từ chân tới đỉnh đầu đều có world_pos.xz < 4m
//     nên SÁNG RÕ hoàn toàn dù hạ camera ngang (pitch 12°), trong khi nền cỏ/cây ở xa ngay sau đầu vẫn TỐI ĐEN!
//   - Bầu trời (độ sâu mặt phẳng xa): giữ màu tối đêm.

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec4 ambient = vec4(1.0);
uniform int light_count = 0;
uniform vec4 lights[48];       // world_x, world_z (m), bán kính (m), cường độ 0..1
uniform vec4 light_colors[48];
uniform int spot_count = 0;
uniform vec4 spot_pos[16];     // world_x, world_y (độ cao đèn cửa), world_z, tầm chiếu R (m)
uniform vec4 spot_dir[16];     // out_x, out_z (hướng rọi ra sân), cos_half_angle, cường độ 0..1

void vertex() {
	POSITION = vec4(VERTEX.xy, 0.0, 1.0);
}

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).x;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	bool is_sky = depth >= 0.9999;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth * 2.0 - 1.0);
#else
	bool is_sky = depth <= 0.0001;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
#endif
	vec3 lit = vec3(0.0);
	if (!is_sky) {
		vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
		view.xyz /= view.w;
		vec3 world_pos = (INV_VIEW_MATRIX * vec4(view.xyz, 1.0)).xyz;
		for (int i = 0; i < 48; i++) {
			if (i >= light_count) {
				break;
			}
			vec4 l = lights[i];
			float r = max(l.z, 0.01);
			float t = clamp(length(world_pos.xz - l.xy) / r, 0.0, 1.0);
			float k = 1.0 - smoothstep(0.55, 1.0, t);
			lit += light_colors[i].rgb * (k * l.w);
		}
		// Đèn chiếu định hướng từ cửa nhà ra ngoài sân (cắt chặt dưới độ cao đèn -> KHÔNG chiếu sáng từ trên trời xuống mái!)
		for (int j = 0; j < 16; j++) {
			if (j >= spot_count) {
				break;
			}
			vec4 sp = spot_pos[j];
			vec4 sd = spot_dir[j];
			float dy = world_pos.y - sp.y;
			if (dy > 0.25) {
				continue;
			}
			vec2 to_p = world_pos.xz - sp.xz;
			float dist = length(to_p);
			if (dist >= sp.w) {
				continue;
			}
			float dist_k = 1.0 - smoothstep(0.12, 1.0, dist / sp.w);
			float cone_k = 1.0;
			if (dist > 0.35) {
				float ca = dot(to_p / dist, sd.xy);
				float edge_k = smoothstep(sd.z, min(sd.z + 0.30, 0.99), ca);
				cone_k = mix(1.0, edge_k, smoothstep(0.35, 0.85, dist));
			}
			float h_fade = 1.0 - smoothstep(-0.15, 0.25, dy);
			lit += vec3(1.0, 0.76, 0.40) * (dist_k * cone_k * h_fade * sd.w);
		}
	}
	lit = min(lit, vec3(1.0));
	vec3 a = ambient.rgb;
	ALBEDO = a + (vec3(1.0) - a) * lit;
}
