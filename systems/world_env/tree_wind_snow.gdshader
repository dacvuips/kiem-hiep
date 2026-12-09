shader_type spatial;
// Lớp tuyết bám trên tán cây 3D: dùng chung chuyển động lắc gió với cây (tree_wind.gdshaderinc).
#include "res://systems/world3d/tree_wind.gdshaderinc"

uniform sampler2D snow_tex : source_color, filter_linear;
uniform vec4 snow_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);

void fragment() {
	vec4 c = texture(snow_tex, UV);
	ALBEDO = c.rgb * snow_tint.rgb;
	ALPHA = c.a * snow_tint.a;
}
