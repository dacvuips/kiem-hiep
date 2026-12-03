shader_type canvas_item;
render_mode unshaded;

// DẢI SƯƠNG MÉP BẢN ĐỒ (MapEdge2D): phủ lên mặt đất ngay trong mép map, đậm dần ra ngoài -> đất tan vào biển mây
// thay vì bị cắt thẳng. Mép lượn sóng theo nhiễu, mây cùng hàm với nền ngoài nên khớp liền.
#include "res://systems/world_env/cloud_sea.gdshaderinc"

uniform vec2 origin;            // toạ độ thế giới góc trên-trái tấm (= góc map)
uniform vec2 rect_size = vec2(512.0);
uniform float band = 220.0;     // độ rộng dải (px)
uniform bool dark_mode = false;  // trong động / trong nhà: mép chìm vào bóng tối như đêm thay vì mây
uniform float pad = 96.0;       // tấm lố ra ngoài khung map bấy nhiêu px (ảnh đất mép thò ra ngoài) -> phủ kín

void fragment() {
	vec2 lp = UV * rect_size - vec2(pad);           // toạ độ trong khung map (âm = ngoài mép)
	vec2 inner = rect_size - vec2(pad * 2.0);
	float dx = min(lp.x, inner.x - lp.x);
	float dy = min(lp.y, inner.y - lp.y) * 2.0;   // mặt đất dẹt: 1 px dọc = 2 px sâu
	float d = min(dx, dy);
	if (d > band * 1.3) {
		discard;
	}
	vec2 world = origin + lp;
	// mép lượn sóng nhưng sát mép (d nhỏ) luôn đặc -> không lộ đường cắt thẳng của ảnh đất
	float wob = (cs_fbm(vec2(world.x, world.y * 2.0) / 260.0 + TIME * 0.03) - 0.5) * band * 0.9;
	float a = 1.0 - smoothstep(band * 0.12, band, d + wob * clamp(d / band, 0.0, 1.0));
	if (a <= 0.003) {
		discard;
	}
	if (dark_mode) {
		COLOR = vec4(vec3(0.02, 0.025, 0.045), a);   // bóng tối như đêm, phủ kín luôn phần ngoài mép
	} else {
		vec4 top = cs_top(world, TIME);
		vec3 col = mix(vec3(0.72, 0.78, 0.87), top.rgb, 0.4 + top.a * 0.6);
		// trong map: đậm theo mây; ngoài mép: đặc (che ảnh đất thò ra) rồi mờ dần vào biển mây ở rìa ngoài tấm
		float k = a * mix(1.0, 0.75 + 0.25 * top.a, clamp(d / band, 0.0, 1.0));
		k *= smoothstep(-pad, -pad * 0.35, d);
		COLOR = vec4(col, k);
	}
}
