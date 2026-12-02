// Gió cho cây (chế độ 3D map đánh quái) — dùng chung cho tree_wind.gdshader (đặc) và tree_wind_faded.gdshader (mờ khi
// cây che nhân vật). Áp lên phần ĐỨNG của tấm hình cây dựng từ ảnh 2D (World3DView._make_card). Toàn bộ trên GPU.
// Gốc cây (VERTEX.y = 0, toạ độ so với chân đế) đứng yên, càng lên ngọn lắc càng mạnh. Lệch pha theo vị trí cây trên thế
// giới -> các cây không lắc đều nhau. Tấm cây quay theo camera nên trục x cục bộ = ngang màn hình.
render_mode unshaded, cull_disabled;

uniform sampler2D tex : source_color, filter_linear;
uniform float strength = 0.035;   // m lệch mỗi m cao (ngọn cây 3 m lắc ~10 cm)
uniform float speed = 1.4;

void vertex() {
	float h = max(VERTEX.y, 0.0);
	vec3 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float ph = wp.x * 0.37 + wp.z * 0.23;
	float t = TIME * speed;
	// gió chính chậm + rung lá nhanh nhỏ; uốn cong để thân dưới gần như đứng yên
	float w = sin(t + ph) * 0.75 + sin(t * 2.3 + ph * 1.7) * 0.25 + 0.2;
	float bend = strength * h * sqrt(h / (h + 1.0));
	VERTEX.x += w * bend;
	VERTEX.z += sin(t * 0.8 + ph * 1.3) * bend * 0.3;
}
