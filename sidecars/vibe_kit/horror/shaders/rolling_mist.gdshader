shader_type fog;

// Layered drifting mist for FogVolumes in Silent Hill / mist-horror scenes.
// Creates swirling density pockets and ground-hugging tendrils rather than flat grey fog.

uniform float density_scale : hint_range(0.0, 2.0) = 0.34;
uniform vec4 mist_albedo : source_color = vec4(0.58, 0.64, 0.70, 1.0);
uniform vec4 mist_emission : source_color = vec4(0.010, 0.016, 0.022, 1.0);
uniform float noise_scale : hint_range(0.02, 1.0) = 0.14;
uniform vec3 drift_velocity = vec3(0.28, 0.02, 0.18);
uniform float height_falloff : hint_range(0.1, 4.0) = 1.45;
uniform float contrast : hint_range(0.5, 3.0) = 1.55;

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash3(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash3(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash3(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash3(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash3(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash3(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash3(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash3(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	float nxy0 = mix(nx00, nx10, f.y);
	float nxy1 = mix(nx01, nx11, f.y);
	return mix(nxy0, nxy1, f.z);
}

float fbm(vec3 p) {
	float v = 0.0;
	float a = 0.55;
	for (int i = 0; i < 3; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec3(13.7, 7.3, 19.1);
		a *= 0.48;
	}
	return v;
}

void fog() {
	vec3 wp = WORLD_POSITION * noise_scale + drift_velocity * TIME * 0.25;
	float n1 = fbm(wp);
	float n2 = vnoise(wp * 2.1 - drift_velocity * TIME * 0.35);
	float wisp = clamp((n1 * 0.72 + n2 * 0.28), 0.0, 1.0);
	wisp = pow(smoothstep(0.18, 0.88, wisp), contrast);

	// Soft edges inside the FogVolume box (UVW is 0..1)
	vec3 edge_d = min(UVW, 1.0 - UVW);
	float edge_fade = smoothstep(0.0, 0.14, min(edge_d.x, edge_d.z));
	float h_fade = pow(clamp(1.0 - UVW.y, 0.0, 1.0), height_falloff);

	DENSITY = density_scale * wisp * edge_fade * h_fade;
	ALBEDO = mist_albedo.rgb;
	EMISSION = mist_emission.rgb * (0.5 + 0.5 * wisp);
}
