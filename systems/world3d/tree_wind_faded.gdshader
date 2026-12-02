shader_type spatial;
// Cây lắc theo gió — bản LÀM MỜ khi cây che nhân vật (trộn alpha), lắc cùng nhịp bản đặc.
#include "res://systems/world3d/tree_wind.gdshaderinc"

uniform float fade_alpha = 0.12;

void fragment() {
	vec4 c = texture(tex, UV);
	ALBEDO = c.rgb;
	ALPHA = c.a * fade_alpha;
}
