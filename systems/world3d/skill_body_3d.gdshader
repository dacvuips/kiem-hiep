shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled;

// CHIÊU THỨC / ĐẠN BAY CÓ HƯỚNG 3D (ActorFrames3D, alpha thường):
//   Ảnh đạn/rồng/kiếm khí VLTK gốc vẽ sẵn ở góc nghiêng 30° (sin 30° = 0,5).
//   Khi hạ camera thấp (< 30°) hoặc nâng cao (> 30°), căn lại độ dốc (shear_y) và độ nén dọc (scale_y)
//   quanh tâm ảnh (center_xy) theo hướng bay so với camera -> mũi chiêu bám đúng đường bay,
//   không bị chúi mũi / chổng đầu / chổng đuôi.

uniform sampler2D tex : source_color, filter_linear;
uniform float shear_y = 0.0;
uniform float scale_y = 1.0;
uniform vec2 center_xy = vec2(0.0, 0.0);

void vertex() {
	VERTEX.y = center_xy.y + (VERTEX.y - center_xy.y) * scale_y + (VERTEX.x - center_xy.x) * shear_y;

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
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec4 c = texture(tex, UV) * COLOR;
	ALBEDO = c.rgb;
	ALPHA = c.a;
}
