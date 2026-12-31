shader_type spatial;
render_mode specular_schlick_ggx;

// Milky, bloodshot dead eyes with tapetum-lucidum flashlight reflectance.
// In mist-horror mode, tapetum_glow rises when the flashlight beam sweeps near the creature,
// making two faint eerie pinpoints catch the light through dense volumetric fog.

uniform vec4 sclera : source_color = vec4(0.86, 0.85, 0.80, 1.0);
uniform vec4 iris : source_color = vec4(0.34, 0.35, 0.33, 1.0);
uniform vec4 glint_color : source_color = vec4(0.80, 0.89, 0.98, 1.0);
uniform float tapetum_glow : hint_range(0.0, 14.0) = 0.38;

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

	// Tapetum lucidum center reflection (brightest in iris/pupil core when facing viewer)
	float facing = pow(clamp(dot(NORMAL, VIEW), 0.0, 1.0), 1.6);
	float core_glint = (1.0 - smoothstep(0.0, 1.15, r)) * facing;

	ALBEDO = col;
	EMISSION = col * min(tapetum_glow, 0.55) + glint_color.rgb * (0.28 + 0.72 * core_glint) * tapetum_glow * 1.65;
	ROUGHNESS = 0.06;
	SPECULAR = 0.95;
}
