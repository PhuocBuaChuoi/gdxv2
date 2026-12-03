shader_type canvas_item;

// Luminance-Preserving Dual-Tone RGBA Recolor Shader
// Chuyển màu sắc tài nguyên neon (gốc cyan/kim loại tối) sang bất kỳ màu RGBA nào
// mà vẫn giữ nguyên độ sắc nét, độ nổi bật ánh sáng neon và độ tương phản khối tối.

uniform vec4 target_color : source_color = vec4(0.0, 0.94, 1.0, 1.0);
uniform float recolor_strength : hint_range(0.0, 1.0) = 0.0;
uniform float base_tint_amount : hint_range(0.0, 1.0) = 0.34;
uniform float accent_boost : hint_range(0.5, 1.8) = 1.08;

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

vec3 hsv2rgb(vec3 c) {
	vec4 K = vec4(1.0, 2.0 / 3.0, 1.0 / 3.0, 3.0);
	vec3 p = abs(fract(c.xxx + K.xyz) * 6.0 - K.www);
	return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0, 1.0), c.y);
}

void fragment() {
	vec4 src = texture(TEXTURE, UV) * COLOR;
	if (src.a <= 0.001 || recolor_strength <= 0.001) {
		COLOR = vec4(src.rgb, src.a * mix(1.0, target_color.a, recolor_strength));
	} else {
		vec3 src_hsv = rgb2hsv(src.rgb);
		vec3 tgt_hsv = rgb2hsv(target_color.rgb);

		// Phân tách thông minh: vùng viền/ánh sáng neon (độ bão hòa cao hoặc sáng rực) vs thân khối tối
		float sat_mask = smoothstep(0.18, 0.56, src_hsv.y);
		float bright_mask = smoothstep(0.68, 0.94, src_hsv.z) * smoothstep(0.08, 0.28, src_hsv.y);
		float accent_mask = clamp(max(sat_mask, bright_mask), 0.0, 1.0);

		// 1. Màu cho phần viền/neon phát sáng: giữ nguyên độ sáng & điểm trắng lõi (hot core)
		float out_accent_s = mix(src_hsv.y * tgt_hsv.y, tgt_hsv.y, 0.72);
		float out_accent_v = clamp(src_hsv.z * mix(0.68, 1.08, tgt_hsv.z) * accent_boost, 0.0, 1.0);
		vec3 accent_rgb = hsv2rgb(vec3(tgt_hsv.x, clamp(out_accent_s, 0.0, 1.0), out_accent_v));
		// Bảo toàn lõi sáng trắng ở các pixel cực sáng (làm màu đỏ/vàng/tím rực như neon thật)
		float hot_core = smoothstep(0.84, 1.0, src_hsv.z) * (1.0 - src_hsv.y * 0.45);
		accent_rgb = mix(accent_rgb, vec3(1.0), hot_core * 0.42 * tgt_hsv.z);

		// 2. Màu cho phần thân khối tối (gạch/kim loại): giữ nguyên bóng đổ, pha nhẹ sắc thái hài hòa
		float out_base_s = clamp(mix(src_hsv.y * 0.45, tgt_hsv.y * 0.48, base_tint_amount), 0.0, 0.65);
		float out_base_v = clamp(src_hsv.z * mix(0.85, 1.08, tgt_hsv.z), 0.0, 1.0);
		vec3 base_rgb = hsv2rgb(vec3(tgt_hsv.x, out_base_s, out_base_v));

		vec3 recolored = mix(base_rgb, accent_rgb, accent_mask);
		vec3 final_rgb = mix(src.rgb, recolored, recolor_strength);
		float final_a = src.a * mix(1.0, target_color.a, recolor_strength);
		COLOR = vec4(final_rgb, final_a);
	}
}
