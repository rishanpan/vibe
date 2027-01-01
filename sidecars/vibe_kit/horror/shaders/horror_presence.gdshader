shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform float dread_intensity : hint_range(0.0, 1.0) = 0.0;
uniform float jumpscare_punch : hint_range(0.0, 1.0) = 0.0;
uniform float hiding_vignette : hint_range(0.0, 1.0) = 0.0;
uniform float time_sec = 0.0;
// Horizontal softening (in pixels) that breaks up faint vertical fog streaks without blurring vertically.
uniform float streak_soften_px : hint_range(0.0, 4.0) = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 centered = uv - vec2(0.5);
	float dist = length(centered);

	// Chromatic aberration + radial blur during jumpscare punch & high dread
	float ca = (0.0025 * dread_intensity + 0.018 * jumpscare_punch) * (0.4 + dist * 1.4);
	vec2 dir = normalize(centered + vec2(0.0001));

	vec3 col;
	col.r = texture(screen_texture, clamp(uv + dir * ca, vec2(0.001), vec2(0.999))).r;
	col.g = texture(screen_texture, uv).g;
	col.b = texture(screen_texture, clamp(uv - dir * ca, vec2(0.001), vec2(0.999))).b;
	if (streak_soften_px > 0.01) {
		float px = streak_soften_px / float(textureSize(screen_texture, 0).x);
		vec3 soft = col * 0.375
			+ texture(screen_texture, clamp(uv + vec2(px, 0.0), vec2(0.001), vec2(0.999))).rgb * 0.25
			+ texture(screen_texture, clamp(uv - vec2(px, 0.0), vec2(0.001), vec2(0.999))).rgb * 0.25
			+ texture(screen_texture, clamp(uv + vec2(2.0 * px, 0.0), vec2(0.001), vec2(0.999))).rgb * 0.0625
			+ texture(screen_texture, clamp(uv - vec2(2.0 * px, 0.0), vec2(0.001), vec2(0.999))).rgb * 0.0625;
		col = soft;
	}

	// Radial motion blur on jumpscare
	if (jumpscare_punch > 0.01) {
		vec3 blur_acc = col;
		for (int i = 1; i <= 4; i++) {
			float f = float(i) * 0.008 * jumpscare_punch;
			blur_acc += texture(screen_texture, clamp(uv - centered * f, vec2(0.001), vec2(0.999))).rgb;
		}
		col = mix(col, blur_acc / 5.0, clamp(jumpscare_punch * 0.85, 0.0, 0.85));
		// Harsh desaturated cold contrast spike on scare impact
		float luma = dot(col, vec3(0.299, 0.587, 0.114));
		col = mix(col, vec3(luma) * vec3(1.06, 0.96, 0.92), jumpscare_punch * 0.42);
		col = clamp((col - 0.5) * (1.0 + jumpscare_punch * 0.45) + 0.5, 0.0, 1.0);
	}

	// Organic film grain + electromagnetic interference static near creature
	// Fine per-pixel grain only; the old coarse 640x360 grain plus scanlines read as a grid.
	float grain = (hash12(FRAGCOORD.xy + vec2(fract(time_sec * 17.3) * 311.0, fract(time_sec * 9.1) * 173.0)) - 0.5);
	float edge_mask = smoothstep(0.22, 0.72, dist);
	col += vec3(grain) * (0.012 + 0.035 * dread_intensity * edge_mask + 0.08 * jumpscare_punch);

	// Pulsing dark screen-edge vignette (and tighter peeking slit when hiding)
	float pulse = 0.92 + 0.08 * sin(time_sec * (3.5 + dread_intensity * 8.0));
	float vig_inner = mix(0.56, 0.24, clamp(dread_intensity * 0.75 + jumpscare_punch * 0.5, 0.0, 1.0));
	float vig = smoothstep(vig_inner, 0.88, dist) * (0.30 + 0.62 * dread_intensity + 0.45 * jumpscare_punch) * pulse;
	col *= (1.0 - clamp(vig, 0.0, 0.92));

	// Hiding peek-slit darkening (vertical slat shadow feel)
	if (hiding_vignette > 0.01) {
		float slit = smoothstep(0.18, 0.44, abs(uv.x - 0.5)) * hiding_vignette;
		float top_bot = smoothstep(0.26, 0.48, abs(uv.y - 0.5)) * hiding_vignette;
		col *= (1.0 - clamp(slit * 0.85 + top_bot * 0.65, 0.0, 0.94));
	}

	COLOR = vec4(col, 1.0);
}
