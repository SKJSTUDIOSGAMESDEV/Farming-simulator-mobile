shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

group_uniforms Realistic_3D_Surface;
uniform float color_saturation : hint_range(0.8, 1.5) = 1.12;
uniform float color_contrast : hint_range(0.8, 1.4) = 1.08;
uniform float roughness_base : hint_range(0.15, 0.95) = 0.46;
uniform float specular_strength : hint_range(0.0, 1.0) = 0.50;
uniform float bump_detail : hint_range(0.0, 0.35) = 0.14;
uniform float bump_scale : hint_range(4.0, 48.0) = 22.0;

group_uniforms Natural_Depth_And_AO;
uniform float bottom_ao_strength : hint_range(0.0, 0.6) = 0.26;
uniform float top_sun_boost : hint_range(0.0, 0.3) = 0.10;
uniform float light_wrap : hint_range(0.0, 0.5) = 0.22;
uniform vec3 shadow_tint : source_color = vec3(0.14, 0.18, 0.26);

group_uniforms Wind_Sway;
uniform float wind_strength : hint_range(0.0, 0.12) = 0.014;
uniform float wind_speed : hint_range(0.5, 4.0) = 1.7;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying float v_local_height;

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float noise3d(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);

	return mix(
		mix(
			mix(hash13(i), hash13(i + vec3(1.0, 0.0, 0.0)), f.x),
			mix(hash13(i + vec3(0.0, 1.0, 0.0)), hash13(i + vec3(1.0, 1.0, 0.0)), f.x),
			f.y
		),
		mix(
			mix(hash13(i + vec3(0.0, 0.0, 1.0)), hash13(i + vec3(1.0, 0.0, 1.0)), f.x),
			mix(hash13(i + vec3(0.0, 1.0, 1.0)), hash13(i + vec3(1.0, 1.0, 1.0)), f.x),
			f.y
		),
		f.z
	);
}

void vertex() {
	v_local_height = clamp(VERTEX.y * 2.2, 0.0, 1.0);
	if (wind_strength > 0.0001) {
		float phase = TIME * wind_speed + MODEL_MATRIX[3].x * 1.7 + MODEL_MATRIX[3].z * 1.3;
		VERTEX.x += sin(phase) * wind_strength * v_local_height;
		VERTEX.z += cos(phase * 0.85) * (wind_strength * 0.7) * v_local_height;
	}
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// 1. Clean Blender Vertex Color ("Col") with balanced contrast & saturation
	vec3 col = COLOR.rgb;
	float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
	col = mix(vec3(luma), col, color_saturation);
	col = clamp((col - 0.5) * color_contrast + 0.5, 0.0, 1.0);

	// 2. Procedural 3D Micro-Normal Bump (removes flat "box" look on mobile)
	float eps = 0.015;
	float n_c = noise3d(v_world_pos * bump_scale);
	float n_x = noise3d((v_world_pos + vec3(eps, 0.0, 0.0)) * bump_scale);
	float n_y = noise3d((v_world_pos + vec3(0.0, eps, 0.0)) * bump_scale);
	float n_z = noise3d((v_world_pos + vec3(0.0, 0.0, eps)) * bump_scale);
	vec3 grad = vec3(n_x - n_c, n_y - n_c, n_z - n_c) / eps;
	vec3 view_grad = (VIEW_MATRIX * vec4(grad, 0.0)).xyz;
	NORMAL = normalize(NORMAL - view_grad * (bump_detail * 0.04));

	// 3. Natural 3D Directional Gradient (Ground AO at bottom + Sky light on top)
	float up_factor = clamp(v_world_normal.y * 0.5 + 0.5, 0.0, 1.0);
	float ao = mix(1.0 - bottom_ao_strength, 1.0 + top_sun_boost, clamp(v_local_height * 0.65 + up_factor * 0.35, 0.0, 1.0));

	// Subtle organic color variation from noise
	float color_var = (n_c - 0.5) * 0.06;
	ALBEDO = clamp(col * ao + color_var, 0.0, 1.0);

	// 4. Realistic Waxy Leaf & Fruit Specular
	ROUGHNESS = clamp(roughness_base + (0.5 - n_c) * 0.14, 0.18, 0.90);
	SPECULAR = specular_strength;
	METALLIC = 0.0;
	EMISSION = vec3(0.0);
}

void light() {
	// Blender-style Soft Wrap Diffuse + Crisp Specular Highlight
	float ndotl = dot(NORMAL, LIGHT);
	float wrapped_diff = clamp((ndotl + light_wrap) / (1.0 + light_wrap), 0.0, 1.0);

	// Soft cool-blue shadow tint in unlit areas instead of muddy grey
	vec3 lit_tint = mix(shadow_tint * 1.4, vec3(1.0), wrapped_diff);
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * ATTENUATION * lit_tint * 0.92;

	// Crisp Blinn-Phong specular reflection for glossy fruits & leaves
	vec3 half_vec = normalize(VIEW + LIGHT);
	float ndoth = max(dot(NORMAL, half_vec), 0.0);
	float shininess = mix(48.0, 8.0, ROUGHNESS);
	float spec = pow(ndoth, shininess) * specular_strength * smoothstep(0.0, 0.2, ndotl);
	SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * spec * 0.45;
}
