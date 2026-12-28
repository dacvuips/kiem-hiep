shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, blend_add;

// CHIÊU THỨC / ĐẠN BAY CÓ HƯỚNG 3D (ActorFrames3D, cộng sáng BLEND_MODE_ADD):
//   Giống skill_body_3d.gdshader với chế độ pha cộng sáng.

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
