shader_type sky;

// BẦU TRỜI chế độ 3D (World3DView): thay nền đen phía chân trời khi hạ camera thấp.
//   Dải màu chân trời -> đỉnh trời, mây trôi theo gió (fbm chiếu lên mặt phẳng mây), sao lúc đêm, quầng mặt trời.
//   Màu ngày / đêm do lớp WorldLight (nhân màu cả khung hình) lo; ở đây chỉ chỉnh nhẹ cho đêm xanh thẫm + hiện sao.
//   night: 0 ngày .. 1 đêm (WorldClock.darkness)   cover: độ phủ mây 0..1 (mưa / sương = nhiều mây xám)

uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform float cover : hint_range(0.0, 1.0) = 0.35;
uniform float grey : hint_range(0.0, 1.0) = 0.0;        // mây xám (mưa, bão)
uniform vec3 horizon_color : source_color = vec3(0.86, 0.90, 0.94);
uniform vec3 zenith_color : source_color = vec3(0.36, 0.58, 0.86);
uniform vec3 sun_dir = vec3(0.4, 0.5, -0.6);           // hướng TỚI mặt trời (đã chuẩn hoá)
uniform vec2 wind = vec2(0.012, 0.004);                 // tốc độ trôi mây (đơn vị mặt phẳng mây / giây)
uniform bool indoor = false;                            // map trong động / trong nhà: không có trời, chỉ bóng tối

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * noise(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		a *= 0.5;
	}
	return v;
}

vec3 base_sky(vec3 dir) {
	float h = clamp(dir.y, 0.0, 1.0);
	vec3 hz = mix(horizon_color, vec3(0.20, 0.24, 0.36), night);
	vec3 zn = mix(zenith_color, vec3(0.05, 0.07, 0.16), night);
	vec3 c = mix(hz, zn, pow(h, 0.55));
	c = mix(c, c * 0.75 + vec3(0.25) * 0.55, grey * 0.6);      // trời mưa: bạc màu
	// dưới chân trời (hiếm thấy vì có mặt đất): giữ màu sương chân trời
	if (dir.y < 0.0) {
		c = hz;
	}
	return c;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 c = base_sky(dir);
	if (indoor) {
		COLOR = vec3(0.02, 0.025, 0.045);
	} else if (AT_CUBEMAP_PASS) {
		COLOR = c;   // bản phản chiếu: chỉ dải màu (rẻ, không cập nhật mây mỗi khung)
	} else {
		// quầng mặt trời ban ngày
		float sd = max(dot(dir, normalize(sun_dir)), 0.0);
		c += vec3(1.0, 0.92, 0.75) * (pow(sd, 400.0) * 1.2 + pow(sd, 12.0) * 0.18) * (1.0 - night) * (1.0 - cover * 0.7);
		// sao ban đêm (lấp lánh), bị mây che
		vec2 suv = dir.xz / (dir.y + 0.35) * 90.0;
		float st = step(0.985, hash(floor(suv)));
		st *= 0.6 + 0.4 * sin(TIME * 2.0 + hash(floor(suv) + 3.1) * 40.0);
		float star_v = st * night * smoothstep(0.05, 0.3, dir.y);
		// mây: chiếu lên mặt phẳng trời, xa chân trời nén lại -> có chiều sâu
		float cloud_a = 0.0;
		vec3 cloud_c = vec3(0.0);
		if (dir.y > 0.0) {
			vec2 uv = dir.xz / (dir.y + 0.12) * 1.6;
			vec2 drift = wind * TIME;
			float n = fbm(uv + drift);
			float n2 = fbm(uv * 2.3 - drift * 1.7 + vec2(5.2, 1.3));
			float d = n * 0.75 + n2 * 0.25;
			float thr = mix(0.62, 0.34, cover);
			cloud_a = smoothstep(thr, thr + 0.22, d);
			cloud_a *= smoothstep(0.0, 0.12, dir.y);              // tan dần sát chân trời (hoà vào sương)
			// mặt dưới mây tối hơn, mép sáng
			float shade = smoothstep(thr, thr + 0.45, d);
			vec3 lit = mix(vec3(1.0, 0.99, 0.97), vec3(0.62, 0.64, 0.70), grey);
			vec3 dark = mix(vec3(0.78, 0.80, 0.86), vec3(0.36, 0.38, 0.44), grey);
			cloud_c = mix(lit, dark, shade * 0.8);
			cloud_c += vec3(1.0, 0.9, 0.7) * pow(max(dot(dir, normalize(sun_dir)), 0.0), 8.0) * 0.25 * (1.0 - night);
			cloud_c = mix(cloud_c, vec3(0.16, 0.18, 0.26), night * 0.85);
		}
		c = mix(c + vec3(star_v), cloud_c, cloud_a * 0.92);
		COLOR = c;
	}
}
