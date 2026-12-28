shader_type spatial;
render_mode unshaded, cull_disabled, depth_prepass_alpha;

// THÂN QUÁI 4 CHÂN 3D (ActorFrames3D):
//   Ảnh quái VLTK gốc được dựng sẵn từ góc nghiêng cố định 30° (sin 30° = 0,5).
//   Khi hạ camera thấp (< 30°) hoặc nâng cao (> 30°), mặt đất và bóng dưới chân dẹt/dốc theo sin(pitch),
//   nên quái 4 chân đi hướng chéo (1, 3, 5, 7) hoặc thẳng vào/ra camera (0, 4) sẽ bị "chổng mông" hoặc "ngửa đầu".
//   Shader căn lại độ dốc thân (shear_y) và độ nén dọc (scale_y) theo góc tia thực từ quái tới camera,
//   đồng thời billboard quay thẳng mặt về camera (giữ scale & chiều sâu phối cảnh xa-nhỏ-gần-to).

uniform sampler2D tex : source_color, filter_linear;
uniform float shear_y = 0.0;
uniform float scale_y = 1.0;

void vertex() {
	VERTEX.y = VERTEX.y * scale_y + VERTEX.x * shear_y;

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
