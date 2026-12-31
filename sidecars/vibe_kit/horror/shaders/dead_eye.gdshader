shader_type spatial;
render_mode specular_schlick_ggx;

// Milky, bloodshot dead eyes with a small dark pupil.
// Eye UV: the front of each eyeball is at u = 0.25, v = 0.5.

uniform vec4 sclera : source_color = vec4(0.74, 0.72, 0.66, 1.0);
uniform vec4 iris : source_color = vec4(0.34, 0.35, 0.33, 1.0);

void fragment() {
	vec2 d = vec2((UV.x - 0.75) * 2.0, (UV.y - 0.5));
	float r = length(d) / 0.16; // 1.0 at the iris edge
	vec3 col = sclera.rgb;
	float veins = smoothstep(0.45, 0.95, 0.5 + 0.5 * sin(UV.x * 140.0 + sin(UV.y * 90.0) * 3.0) * sin(UV.y * 170.0));
	col = mix(col, vec3(0.42, 0.16, 0.15), veins * smoothstep(1.0, 2.2, r) * 0.55);
	col *= mix(1.0, 0.62, smoothstep(2.0, 3.2, r));
	float ir = 1.0 - smoothstep(0.92, 1.05, r);
	col = mix(col, iris.rgb, ir);
	float pu = 1.0 - smoothstep(0.42, 0.52, r);
	col = mix(col, vec3(0.005, 0.005, 0.006), pu);
	// cataract film
	col = mix(col, vec3(0.70, 0.70, 0.67), 0.18);
	ALBEDO = col;
	EMISSION = col * 0.22;
	ROUGHNESS = 0.15;
	SPECULAR = 0.6;
}
