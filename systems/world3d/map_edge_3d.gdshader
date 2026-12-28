shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

// MÉP BẢN ĐỒ CHẾ ĐỘ 3D (World3DView):
//   Xóa đường cắt thẳng ở 4 mép bản đồ bằng dải sương mây trắng lượn sóng phủ lên rìa đất,
//   nối liền ra biển mây trắng bên ngoài (cùng phong cách MapEdge2D / cloud_sea.gdshaderinc)
//   và tan dần vào lớp sương xa chân trời (_env.fog_light_color).
//   Trong động / trong nhà (dark_mode = true): mép đất chìm vào bóng tối như đêm.

uniform vec2 map_min = vec2(-10000.0, -10000.0);   // góc nhỏ nhất khung map (m 3D: x, z)
uniform vec2 map_max = vec2(10000.0, 10000.0);     // góc lớn nhất khung map (m 3D: x, z)
uniform float band = 2.6;                          // bề rộng dải sương xóa mép bên trong map (m)
uniform bool dark_mode = false;
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform float grey : hint_range(0.0, 1.0) = 0.0;
uniform vec2 wind = vec2(0.09, 0.05);              // tốc độ mây trôi (m / giây)

varying vec2 world_xz;

float me_hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float me_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(me_hash(i), me_hash(i + vec2(1.0, 0.0)), u.x),
			mix(me_hash(i + vec2(0.0, 1.0)), me_hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float me_fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * me_noise(p);
		p = p * 2.07 + vec2(13.7, 7.9);
		a *= 0.5;
	}
	return v;
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_xz = wp.xz;
}

void fragment() {
	// Khoảng cách có dấu tới mép gần nhất của khung bản đồ (> 0: trong map, <= 0: ngoài mép map)
	float dx = min(world_xz.x - map_min.x, map_max.x - world_xz.x);
	float dz = min(world_xz.y - map_min.y, map_max.y - world_xz.y);
	float d = min(dx, dz);

	// Sâu bên trong bản đồ -> bỏ qua hoàn toàn để đất / bóng / cỏ hiện nguyên gốc
	if (d > band * 1.35) {
		discard;
	}

	// Mép lượn sóng tự nhiên nhưng sát mép (d <= 0) luôn đặc 100% -> xóa sạch đường cắt thẳng của nền đất
	float wob = (me_fbm(world_xz / 2.6 + TIME * 0.03) - 0.5) * band * 0.9;
	float a = 1.0 - smoothstep(band * 0.12, band, d + wob * clamp(d / band, 0.0, 1.0));
	if (a <= 0.003) {
		discard;
	}

	if (dark_mode) {
		ALBEDO = vec3(0.02, 0.025, 0.045);
		ALPHA = a;
	} else {
		// Hai tầng mây trắng trôi nhẹ theo gió (khớp cloud_sea.gdshaderinc của bản 2D)
		vec2 p = world_xz / 9.0;
		vec2 dr = wind * TIME / 9.0;
		vec2 q = vec2(me_fbm(p + dr * 0.6), me_fbm(p + vec2(4.1, 2.7) - dr * 0.4));
		float cn = me_fbm(p * 1.3 + q * 1.4 + dr);
		float dens = smoothstep(0.28, 0.72, cn);
		float shade = smoothstep(0.45, 0.85, cn);
		vec3 top_col = mix(vec3(0.84, 0.88, 0.93), vec3(0.98, 0.99, 1.0), shade);

		vec2 pd = world_xz / 14.0 + wind * TIME * 0.5 / 14.0;
		float dd = me_fbm(pd + vec2(31.0, 17.0));
		vec3 base_col = mix(vec3(0.74, 0.80, 0.88), vec3(0.86, 0.90, 0.94), smoothstep(0.3, 0.75, dd));

		vec3 col = mix(base_col, top_col, 0.45 + dens * 0.5);
		// Nhuộm khớp sương chân trời lúc đêm / trời mưa bão
		col = mix(col, col * vec3(0.24, 0.28, 0.42), night * 0.85);
		col = mix(col, col * 0.75 + vec3(0.14), grey * 0.6);

		// Trong dải mép: đậm dần theo cuộn mây; ngoài mép (d <= 0): đặc 100% che sạch nền đất dự phòng
		float k = a * mix(1.0, 0.78 + 0.22 * dens, clamp(d / band, 0.0, 1.0));
		ALBEDO = col;
		ALPHA = k;
	}
}
