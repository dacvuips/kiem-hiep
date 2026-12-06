// Gió cho cây (chế độ 3D map đánh quái) — dùng chung cho tree_wind.gdshader (đặc) và tree_wind_faded.gdshader (mờ khi
// cây che nhân vật). Áp lên phần ĐỨNG của tấm hình cây dựng từ ảnh 2D (World3DView._make_card). Toàn bộ trên GPU.
// Gốc cây (VERTEX.y = 0, toạ độ so với chân đế) đứng yên, càng lên ngọn lắc càng mạnh. Lệch pha theo vị trí cây trên thế
// giới -> các cây không lắc đều nhau. Tấm cây quay theo camera nên trục x cục bộ = ngang màn hình.
render_mode unshaded, cull_disabled;

uniform sampler2D tex : source_color, filter_linear;
uniform float strength = 0.035;   // m lệch mỗi m cao (ngọn cây 3 m lắc ~10 cm)
uniform float speed = 1.4;
uniform float leaf_flutter = 0.0045; // biên độ rung từng cụm lá theo UV
uniform float leaf_freq = 28.0;      // mật độ cụm lá lệch pha nhau
uniform float leaf_speed = 3.2;      // tốc độ xào xạc lá

varying float v_tree_phase;

void vertex() {
	float h = max(VERTEX.y, 0.0);
	vec3 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float ph = wp.x * 0.37 + wp.z * 0.23;
	v_tree_phase = ph;
	float t = TIME * speed;
	// gió chính chậm + rung lá nhanh nhỏ; uốn cong để thân dưới gần như đứng yên
	float w = sin(t + ph) * 0.75 + sin(t * 2.3 + ph * 1.7) * 0.25 + 0.2;
	float bend = strength * h * sqrt(h / (h + 1.0));
	VERTEX.x += w * bend;
	VERTEX.z += sin(t * 0.8 + ph * 1.3) * bend * 0.3;
}

vec4 sample_leaf_flutter(vec2 uv) {
	vec4 base = texture(tex, uv);
	// Chỉ rung vùng tán lá (sắc xanh lá nổi trội), giữ nguyên thân/cành gỗ.
	float green = smoothstep(0.015, 0.10, base.g - max(base.r, base.b) * 0.92);
	float t1 = TIME * leaf_speed + v_tree_phase;
	float p1 = uv.x * leaf_freq + uv.y * (leaf_freq * 0.73);
	float p2 = uv.x * (leaf_freq * 1.61) - uv.y * (leaf_freq * 1.37);
	vec2 off = vec2(
		sin(t1 + p1) * 0.65 + cos(t1 * 1.43 + p2) * 0.35,
		cos(t1 * 1.17 + p1 * 1.13) * 0.5 + sin(t1 * 1.71 - p2) * 0.5
	) * (leaf_flutter * green * base.a);
	return texture(tex, clamp(uv + off, vec2(0.001), vec2(0.999)));
}
