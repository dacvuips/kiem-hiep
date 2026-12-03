shader_type canvas_item;
render_mode blend_mul, unshaded;

// Ánh sáng thế giới (WorldAmbience): NHÂN màu lên toàn khung hình dưới HUD.
//   ambient = màu trời (trắng = ban ngày, vàng cam = chiều, xanh tối = đêm, nhuộm thêm theo mùa).
//   Mỗi nguồn sáng (người chơi, chiêu thức) đẩy chỗ đó về màu của nó -> đêm tối nhưng sáng quanh người / quanh chiêu.
// Toạ độ đèn = pixel của khung hình (cùng hệ với CanvasLayer UI), bán kính theo pixel, quầng dẹt theo mặt đất.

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
		d.y *= 1.55;                     // quầng nằm trên mặt đất: dẹt theo chiều dọc
		float r = max(l.z, 1.0);
		float k = clamp(1.0 - length(d) / r, 0.0, 1.0);
		k = k * k * (3.0 - 2.0 * k);
		lit += light_colors[i].rgb * (k * l.w);
	}
	lit = min(lit, vec3(1.0));
	vec3 a = ambient.rgb;
	COLOR = vec4(a + (vec3(1.0) - a) * lit, 1.0);
}
