// BIỂN MÂY dùng chung cho nền ngoài bản đồ (cloud_sea_bg) và dải sương mép bản đồ (map_edge_band):
// cùng 1 hàm theo TOẠ ĐỘ THẾ GIỚI + TIME -> mây ở mép map khớp liền với biển mây bên ngoài.
// Màu ngày / đêm / chiều do lớp WorldLight nhân lên sau, ở đây chỉ vẽ màu ban ngày.

uniform vec2 wind = vec2(9.0, 2.5);    // px thế giới / giây

float cs_hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float cs_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(cs_hash(i), cs_hash(i + vec2(1.0, 0.0)), u.x),
			mix(cs_hash(i + vec2(0.0, 1.0)), cs_hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float cs_fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * cs_noise(p);
		p = p * 2.07 + vec2(13.7, 7.9);
		a *= 0.5;
	}
	return v;
}

// Mặt mây phía trên (khớp với dải mép map). Nhìn từ trên chéo xuống: dẹt theo chiều dọc (y x2).
vec4 cs_top(vec2 world, float t) {
	vec2 p = vec2(world.x, world.y * 2.0) / 900.0;
	vec2 dr = wind * t / 900.0;
	// bẻ cong (domain warp) -> mây cuộn, không chỉ trượt thẳng
	vec2 q = vec2(cs_fbm(p + dr * 0.6), cs_fbm(p + vec2(4.1, 2.7) - dr * 0.4));
	float d = cs_fbm(p * 1.3 + q * 1.4 + dr);
	float dens = smoothstep(0.30, 0.72, d);
	float shade = smoothstep(0.45, 0.85, d);
	vec3 col = mix(vec3(0.80, 0.84, 0.90), vec3(0.98, 0.99, 1.0), shade);
	return vec4(col, dens);
}

// Biển mây đầy đủ: tầng sâu (trôi chậm hơn -> có chiều sâu) + mặt mây trên.
vec3 cs_sea(vec2 world, vec2 cam_center, float t) {
	vec2 deep = cam_center + (world - cam_center) * 0.82;   // thị sai: tầng dưới xa hơn, dịch ít hơn
	vec2 pd = vec2(deep.x, deep.y * 2.0) / 1400.0 + wind * t * 0.5 / 1400.0;
	float dd = cs_fbm(pd + vec2(31.0, 17.0));
	vec3 col = mix(vec3(0.52, 0.60, 0.72), vec3(0.72, 0.78, 0.87), smoothstep(0.3, 0.75, dd));
	vec4 top = cs_top(world, t);
	return mix(col, top.rgb, top.a * 0.9);
}
