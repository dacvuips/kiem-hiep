shader_type spatial;
// Mặt đất 3D (World3DView.make_ground_quad): màu Y NHƯ ẢNH 2D (không chịu ánh sáng) nhưng NHẬN BÓNG THẬT của mặt trời
// (cây, cột, đá... đổ bóng bằng tấm hình đứng — World3DView._shadow_caster). Chỗ khuất nắng tối còn `shade` lần màu gốc.
//   ra màu = ảnh · (shade + (1 - shade) · nắng)   — nắng = 1 ngoài bóng, 0 trong bóng (ATTENUATION).
render_mode cull_disabled, ambient_light_disabled, specular_disabled;

uniform sampler2D tex : source_color, filter_linear;
uniform float shade = 0.58;
uniform float cut = 0.5;   // ngưỡng alpha cắt
// Phần nắng trong light() bị bộ dựng hình nhân thêm ~2,65 lần (đo: chỉ emission = đúng màu 2D; thêm nắng = sáng hơn
// 1,52 lần tuyến tính) -> chia lại để chỗ có nắng ra ĐÚNG màu ảnh 2D.
uniform float light_gain = 2.65;

void fragment() {
	vec4 c = texture(tex, UV);
	ALBEDO = c.rgb;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = cut;
	EMISSION = c.rgb * shade;
}

void light() {
	DIFFUSE_LIGHT += vec3((1.0 - shade) * ATTENUATION / light_gain);
}
