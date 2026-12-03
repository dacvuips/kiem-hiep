shader_type canvas_item;

// Quả đất nhỏ cạnh bản đồ nhỏ (WorldGlobe): khối cầu biển + lục địa tự quay; phía được chiếu sáng xoay theo giờ trong
// ngày của WorldClock (ban ngày sáng trọn, chiều nửa vàng cam, đêm tối chỉ còn ánh trăng xanh + đèn thành phố).

uniform float spin = 0.0;            // góc quay của quả đất (radian)
uniform vec3 light_dir = vec3(0.0, 0.0, 1.0);
uniform vec4 light_col : source_color = vec4(1.0);
uniform float night = 0.0;           // 0 ngày .. 1 đêm: đèn thành phố bên tối

float land(vec2 ll) {
	float lon = ll.x;
	float lat = ll.y;
	float f = sin(lon * 3.0 + sin(lat * 4.0) * 1.3) * cos(lat * 2.6 + sin(lon * 2.0) * 0.8);
	f += 0.45 * sin(lon * 7.0 + lat * 5.0) * cos(lat * 3.0 - lon);
	f += 0.2 * sin(lon * 13.0 - lat * 11.0);
	return f;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float edge = 1.0 - smoothstep(0.96, 1.0, r);
	if (r > 1.0) {
		COLOR = vec4(0.0);
	} else {
		float z = sqrt(max(1.0 - r * r, 0.0));
		vec3 n = vec3(p.x, -p.y, z);
		float lon = atan(n.x, n.z) + spin;
		float lat = asin(clamp(n.y, -1.0, 1.0));
		float l = land(vec2(lon, lat));
		float is_land = smoothstep(0.32, 0.42, l);
		float ice = smoothstep(1.15, 1.35, abs(lat));
		vec3 ocean = mix(vec3(0.07, 0.22, 0.52), vec3(0.12, 0.38, 0.72), z);
		vec3 ground = mix(vec3(0.22, 0.52, 0.24), vec3(0.55, 0.50, 0.30), smoothstep(0.6, 0.9, l));
		vec3 base = mix(ocean, ground, is_land);
		base = mix(base, vec3(0.92, 0.95, 1.0), ice);
		float diff = clamp(dot(n, normalize(light_dir)), 0.0, 1.0);
		float lit = smoothstep(-0.05, 0.35, dot(n, normalize(light_dir)));
		vec3 col = base * (0.16 + 0.95 * diff) * mix(vec3(0.35, 0.42, 0.75), light_col.rgb, lit);
		// đèn thành phố ở phía tối
		float city = is_land * (1.0 - lit) * night * step(0.82, fract(sin(dot(floor(vec2(lon, lat) * 9.0), vec2(12.9898, 78.233))) * 43758.5453));
		col += vec3(1.0, 0.8, 0.45) * city * 0.8;
		// viền khí quyển
		float rim = pow(1.0 - z, 2.5);
		col += mix(vec3(0.25, 0.45, 0.9), light_col.rgb, 0.4) * rim * (0.35 + 0.65 * lit);
		COLOR = vec4(col, edge);
	}
}
