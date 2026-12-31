shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_back;

// Dead skin for the Hollow Stalker. Detail is projected triplanar in model space,
// so there are no UV seams. Works in Forward+, Mobile and Compatibility.

uniform vec4 skin_tint : source_color = vec4(0.56, 0.535, 0.50, 1.0);
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_rough : filter_linear_mipmap, repeat_enable;
uniform float detail_scale = 7.0;
uniform float normal_strength = 1.0;
uniform float face_detail = 1.0;
uniform float roughness_base = 0.80;
uniform float specular_level = 0.28;
uniform vec4 sss_color : source_color = vec4(0.42, 0.20, 0.16, 1.0);
uniform float sss_strength = 0.55;
uniform float rim_strength = 0.10;

varying vec3 obj_pos;
varying vec3 obj_nrm;
varying vec4 vtx_col;

void vertex() {
	obj_pos = VERTEX;
	obj_nrm = NORMAL;
	vtx_col = COLOR;
}

vec3 tri_weights(vec3 n) {
	vec3 w = pow(abs(n), vec3(5.0));
	return w / max(w.x + w.y + w.z, 1e-4);
}

void fragment() {
	vec3 w = tri_weights(normalize(obj_nrm));
	vec3 p = obj_pos * detail_scale;

	vec3 alb = texture(detail_albedo, p.zy).rgb * w.x
		+ texture(detail_albedo, p.xz).rgb * w.y
		+ texture(detail_albedo, p.xy).rgb * w.z;

	float rgh = texture(detail_rough, p.zy).g * w.x
		+ texture(detail_rough, p.xz).g * w.y
		+ texture(detail_rough, p.xy).g * w.z;

	// Triplanar normal: sample tangent normals and reorient to each projection axis (whiteout blend)
	vec3 tn_x = texture(detail_normal, p.zy).xyz * 2.0 - 1.0;
	vec3 tn_y = texture(detail_normal, p.xz).xyz * 2.0 - 1.0;
	vec3 tn_z = texture(detail_normal, p.xy).xyz * 2.0 - 1.0;
	vec3 n_obj = normalize(obj_nrm);
	vec3 nx = vec3(tn_x.z * sign(n_obj.x + 1e-5), tn_x.y, tn_x.x);
	vec3 ny = vec3(tn_y.x, tn_y.z * sign(n_obj.y + 1e-5), tn_y.y);
	vec3 nz = vec3(tn_z.x, tn_z.y, tn_z.z * sign(n_obj.z + 1e-5));
	vec3 n_detail = normalize(nx * w.x + ny * w.y + nz * w.z);
	vec3 n_view = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n_detail, 0.0)).xyz);
	NORMAL = normalize(mix(NORMAL, n_view, normal_strength));

	// Face: stretched, pulled skin. Fine vertical drag lines on the cheeks and
	// horizontal forehead creases, plus thin veins, strongest on the front of the head.
	float head = smoothstep(2.05, 2.22, obj_pos.y) * smoothstep(0.02, 0.16, obj_pos.z);
	float drag = sin(obj_pos.x * 210.0 + sin(obj_pos.y * 38.0) * 1.6);
	float brow = sin(obj_pos.y * 240.0 + sin(obj_pos.x * 26.0) * 2.0);
	float forehead = smoothstep(2.46, 2.52, obj_pos.y);
	float lines = mix(drag, brow, forehead);
	float vein = sin(obj_pos.x * 70.0 + obj_pos.y * 23.0) * sin(obj_pos.y * 55.0 - obj_pos.x * 17.0);
	vein = smoothstep(0.72, 0.98, vein);
	vec3 pull = normalize(n_view + vec3(lines * 0.55, mix(0.0, lines * 0.45, forehead), 0.0) * head * face_detail);
	NORMAL = normalize(mix(NORMAL, pull, 0.65 * head));

	float alb_l = dot(alb, vec3(0.333));
	// push vein and wrinkle contrast in the albedo
	alb_l = clamp(0.78 + (alb_l - 0.78) * 2.4, 0.25, 1.15);
	vec3 base = vtx_col.rgb * skin_tint.rgb * alb_l;

	// Corpse mottling: broad blotches of grey-green and bruised purple, plus darker grime
	vec3 q = obj_pos;
	float blot = 0.5 + 0.5 * sin(q.x * 23.0 + sin(q.y * 17.0) * 2.0) * sin(q.y * 13.0 + q.z * 19.0);
	float blot2 = 0.5 + 0.5 * sin(q.y * 41.0 + q.x * 29.0) * sin(q.z * 37.0 - q.y * 11.0);
	float bruise = smoothstep(0.55, 0.9, blot) ;
	float sick = smoothstep(0.5, 0.95, blot2);
	base *= mix(vec3(1.0), vec3(0.62, 0.66, 0.60), sick * 0.7);
	base = mix(base, base * vec3(0.55, 0.42, 0.48), bruise * 0.65);
	// vertex colours carry socket, mouth and grime darkening; push them harder
	float vc = dot(vtx_col.rgb, vec3(0.333));
	base *= mix(0.35, 1.0, smoothstep(0.05, 0.48, vc));
	base *= 1.0 - head * (smoothstep(0.55, 0.95, abs(lines)) * 0.16 + vein * 0.22);
	base = mix(base, base * vec3(0.72, 0.78, 0.92), head * vein * 0.55);
	ALBEDO = base;
	ROUGHNESS = clamp(roughness_base + (rgh - 0.78) * 0.6, 0.68, 0.90);
	SPECULAR = specular_level;
	METALLIC = 0.0;
	SSS_STRENGTH = 0.45;
	SSS_TRANSMITTANCE_COLOR = vec4(0.55, 0.18, 0.14, 1.0);
	SSS_TRANSMITTANCE_DEPTH = 0.25;

	// Fake subsurface: light bleeding through from behind, strongest at thin silhouettes
	vec3 L = normalize(vec3(0.25, 0.35, 1.0)); // view-space approximation toward the camera/flashlight
	float back = pow(clamp(dot(VIEW, -NORMAL) * 0.5 + 0.5, 0.0, 1.0), 2.0);
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float thin = clamp(fres * 0.9 + 0.15, 0.0, 1.0);
	EMISSION = sss_color.rgb * base * sss_strength * fres * 0.55 + base * rim_strength * fres * 0.4;
}
