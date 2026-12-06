shader_type spatial;
// Cây lắc theo gió — bản ĐẶC (cắt alpha ngưỡng cao như _card_material: bỏ bóng vẽ sẵn alpha ~50%).
#include "res://systems/world3d/tree_wind.gdshaderinc"

uniform float scissor = 0.7;

void fragment() {
	vec4 c = sample_leaf_flutter(UV);
	ALBEDO = c.rgb;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = scissor;
}
