shader_type canvas_item;
render_mode blend_mul, unshaded;

// Ánh sáng thế giới CHẾ ĐỘ 2D (WorldAmbience): NHÂN màu lên toàn khung hình dưới HUD.
//   Chế độ 3D dùng world_light_3d.gdshader (dựng toạ độ 3D thật từ depth buffer trong SubViewport 3D).
//   Ở 2D isometric, nén trục Y (~1.85) để quầng sáng 400px nằm phẳng trên mặt đất 2D.

const int MAX_LIGHTS = 48;
uniform vec4 ambient : source_color = vec4(1.0);
uniform vec2 rect_size = vec2(1280.0, 720.0);
uniform int light_count = 0;
uniform vec4 lights[48];       // x, y (px), bán kính (px), cường độ 0..1
uniform vec4 light_colors[48];

void fragment() {
	vec2 p = UV * rect_size;
	vec3 lit = vec3(0.0);
	for (int i = 0; i < MAX_LIGHTS; i++) {
		if (i >= light_count) {
			break;
		}
		vec4 l = lights[i];
		vec2 d = p - l.xy;
		d.y *= 1.85;           // nén trục Y theo mặt đất isometric 2D
		float r = max(l.z, 1.0);
		float t = clamp(length(d) / r, 0.0, 1.0);
		float k = 1.0 - smoothstep(0.55, 1.0, t);
		lit += light_colors[i].rgb * (k * l.w);
	}
	lit = min(lit, vec3(1.0));
	vec3 a = ambient.rgb;
	COLOR = vec4(a + (vec3(1.0) - a) * lit, 1.0);
}
