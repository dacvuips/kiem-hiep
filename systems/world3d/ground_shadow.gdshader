shader_type spatial;
// Mặt đất 3D (World3DView.make_ground_quad): màu Y NHƯ ẢNH 2D (không chịu ánh sáng) nhưng NHẬN BÓNG THẬT của mặt trời
// (cây, cột, đá... đổ bóng bằng tấm hình đứng — World3DView._shadow_caster). Chỗ khuất nắng tối còn `shade` lần màu gốc.
//   ra màu = ảnh · (shade + (1 - shade) · nắng)   — nắng = 1 ngoài bóng, 0 trong bóng (ATTENUATION).
render_mode cull_disabled, ambient_light_disabled, specular_disabled;

uniform sampler2D tex : source_color, filter_linear;
uniform float shade = 0.58;
uniform float cut = 0.5;   // ngưỡng alpha cắt
// Bóng vẽ sẵn của ảnh VLTK = điểm gần đen alpha ~0,5, sát ngưỡng `cut` -> hiện thành mảng ĐEN ĐẶC trên đất. Riêng điểm gần
// đen phải đặc hơn ngưỡng này mới vẽ (đã có bóng thật); mảng phủ CÓ MÀU nửa trong suốt (cỏ, nền) vẫn theo `cut`.
uniform float shadow_cut = 0.7;
const float SHADOW_LUM = 0.01;   // độ sáng tuyến tính (~ 25/255 trên ảnh)
// Phần nắng trong light() bị bộ dựng hình nhân thêm ~2,65 lần (đo: chỉ emission = đúng màu 2D; thêm nắng = sáng hơn
// 1,52 lần tuyến tính) -> chia lại để chỗ có nắng ra ĐÚNG màu ảnh 2D.
uniform float light_gain = 2.65;

void fragment() {
	vec4 c = texture(tex, UV);
	ALBEDO = c.rgb;
	bool painted_shadow = max(c.r, max(c.g, c.b)) < SHADOW_LUM && c.a < shadow_cut;
	ALPHA = painted_shadow ? 0.0 : c.a;
	ALPHA_SCISSOR_THRESHOLD = cut;
	EMISSION = c.rgb * shade;
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		// Giữ nguyên độ sáng ảnh 2D ban ngày (sun.light_energy = 0.8), dịu dần theo ánh trăng ban đêm
		float sun_k = clamp(LIGHT_COLOR.r / 0.8, 0.0, 1.0);
		DIFFUSE_LIGHT += vec3((1.0 - shade) * ATTENUATION * sun_k / light_gain);
	} else {
		// Đèn ấm từ trong nhà (SpotLight3D shadow_enabled) hắt sáng ra sân/đường + đổ bóng thật từ cột hiên, người, ngựa, quái
		float ndl = max(dot(NORMAL, LIGHT), 0.30);
		DIFFUSE_LIGHT += LIGHT_COLOR * (ATTENUATION * ndl * 0.36);
	}
}
