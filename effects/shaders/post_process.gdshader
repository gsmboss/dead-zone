shader_type canvas_item;
render_mode unshaded;
// Пост-обработка «реализм» (Realism): цветокоррекция кадра, резкость, виньетка, зерно плёнки,
// хроматическая аберрация по краям. Работает на Compatibility (OpenGL) — читает экран через hint_screen_texture.
// Слой лежит под интерфейсом: меняется только 3D-картинка.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
// Экспозиция и контраст (S-кривая «плёнки»)
uniform float exposure : hint_range(0.5, 1.5) = 1.0;
uniform float contrast : hint_range(0.0, 1.0) = 0.35;
// Насыщенность и подкрашивание теней (холоднее) и светов (теплее)
uniform float saturation : hint_range(0.0, 2.0) = 0.9;
uniform vec3 shadow_tint : source_color = vec3(0.94, 1.0, 1.06);
uniform vec3 highlight_tint : source_color = vec3(1.02, 1.0, 0.97);
uniform float tint_strength : hint_range(0.0, 1.0) = 1.0;
// Подъём чёрного (кадр не «проваливается» в чистый чёрный)
uniform float lift : hint_range(0.0, 0.1) = 0.015;
// Резкость (возвращает детали при уменьшенном разрешении 3D)
uniform float sharpen : hint_range(0.0, 1.0) = 0.0;
// Затемнение краёв
uniform float vignette : hint_range(0.0, 1.0) = 0.35;
uniform float vignette_softness : hint_range(0.1, 1.0) = 0.55;
// Зерно плёнки и цветные края
uniform float grain : hint_range(0.0, 0.2) = 0.0;
uniform float aberration : hint_range(0.0, 0.01) = 0.0;

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 color = texture(screen_tex, uv).rgb;
	vec2 centered = uv - 0.5;

	if (aberration > 0.0) {
		vec2 shift = centered * aberration * 2.0;
		color.r = texture(screen_tex, uv + shift).r;
		color.b = texture(screen_tex, uv - shift).b;
	}
	if (sharpen > 0.0) {
		vec2 px = SCREEN_PIXEL_SIZE;
		vec3 around = texture(screen_tex, uv + vec2(px.x, 0.0)).rgb
			+ texture(screen_tex, uv - vec2(px.x, 0.0)).rgb
			+ texture(screen_tex, uv + vec2(0.0, px.y)).rgb
			+ texture(screen_tex, uv - vec2(0.0, px.y)).rgb;
		color += (color - around * 0.25) * sharpen;
	}

	color = max(color * exposure, vec3(0.0));
	// Мягкая S-кривая: тени глубже, света плотнее, без обрезки
	vec3 curved = color * color * (3.0 - 2.0 * clamp(color, 0.0, 1.0));
	color = mix(color, curved, contrast);

	float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
	color = mix(vec3(luma), color, saturation);
	// Раздельное тонирование: холодные тени, тёплые света
	vec3 toned = color * mix(shadow_tint, highlight_tint, smoothstep(0.15, 0.75, luma));
	color = mix(color, toned, tint_strength);
	color = lift + color * (1.0 - lift);

	if (vignette > 0.0) {
		float dist = length(centered * vec2(1.0, 0.8)) * 1.4142;
		color *= 1.0 - vignette * smoothstep(1.0 - vignette_softness, 1.0 + vignette_softness * 0.3, dist);
	}
	if (grain > 0.0) {
		float noise = hash(FRAGCOORD.xy + fract(TIME * 7.13) * 917.0) - 0.5;
		// Зерно заметнее в полутонах, как у плёнки
		color += noise * grain * (1.0 - abs(luma - 0.5) * 1.4);
	}
	COLOR = vec4(clamp(color, 0.0, 1.0), 1.0);
}
