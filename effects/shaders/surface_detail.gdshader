shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;
// Поверхность «реализм» (Realism) для простых материалов без текстур (CSG-коробки, примитивы уровней):
// мировой трипланарный шум — неровность бетона/асфальта и пятна, грязь у земли на стенах,
// лёгкий разброс шероховатости. Берёт цвет, шероховатость и металл исходного материала.

uniform vec4 albedo : source_color = vec4(1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.9;
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
// Крупные пятна: размер (меньше — крупнее) и сила
uniform float detail_scale = 0.22;
uniform float detail_strength : hint_range(0.0, 1.0) = 0.2;
// Мелкое зерно (второй слой шума — только на высоком качестве)
uniform bool fine_detail = false;
uniform float fine_scale = 1.1;
uniform float fine_strength : hint_range(0.0, 1.0) = 0.18;
// Грязь внизу стен: высота от ground_y и сила
uniform float ground_y = 0.0;
uniform float grime_height = 0.8;
uniform float grime_strength : hint_range(0.0, 1.0) = 0.35;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float triplanar(vec3 p, vec3 weights) {
	return texture(noise_tex, p.zy).r * weights.x
		+ texture(noise_tex, p.xz).r * weights.y
		+ texture(noise_tex, p.xy).r * weights.z;
}

void fragment() {
	vec3 weights = pow(abs(world_normal), vec3(4.0));
	weights /= max(weights.x + weights.y + weights.z, 0.0001);
	float big = triplanar(world_pos * detail_scale, weights);
	float shade = mix(1.0 - detail_strength, 1.0 + detail_strength * 0.25, big);
	float rough = roughness + (big - 0.5) * 0.25;
	if (fine_detail) {
		float fine = triplanar(world_pos * fine_scale, weights);
		shade *= mix(1.0 - fine_strength, 1.0, fine);
		rough += (fine - 0.5) * 0.15;
	}
	// Грязь у земли — только на вертикальных гранях, с рваным краем по шуму
	float height = world_pos.y - ground_y + (big - 0.5) * grime_height * 0.6;
	float grime = (1.0 - smoothstep(0.0, grime_height, height)) * (1.0 - weights.y);
	shade *= 1.0 - grime * grime_strength;
	ALBEDO = albedo.rgb * shade;
	ROUGHNESS = clamp(rough, 0.05, 1.0);
	METALLIC = metallic;
}
