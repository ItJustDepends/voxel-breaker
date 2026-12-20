shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert, specular_schlick_ggx;

uniform float half_extent = 0.3025;
uniform float bevel_width = 0.15;
uniform float global_pulse_boost = 1.0;

varying flat vec4 v_custom;
varying flat vec4 v_color;
varying flat vec4 v_mat_params; // x=rough, y=metal, z=pulse, w=rim_boost
varying flat vec3 v_crack_seed;
varying vec3 v_norm_pos;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
	v_color = COLOR;
	v_norm_pos = VERTEX / max(half_extent, 0.001);

	vec3 cell_world = MODEL_MATRIX[3].xyz;
	v_crack_seed = floor(cell_world * 1.6) * 0.73;

	// Precompute per-instance material finish and pulsing wave once per vertex
	// (eliminates fragment-level style_tag branching and fragment sin() calls on RDNA2/Deck).
	float style_tag = INSTANCE_CUSTOM.a;
	float rough = 0.34;
	float metal = 0.12;
	float pulse = 1.0;
	float rim_boost = 0.0;

	if (style_tag > 0.5 && style_tag < 1.5) {
		// Armored: brushed steel plating with high metallic specular
		rough = 0.20;
		metal = 0.88;
		rim_boost = 0.22;
	} else if (style_tag >= 1.5 && style_tag < 2.5) {
		// Explosive: pulsing volatile ember hazard
		rough = 0.28;
		metal = 0.24;
		float wave = 0.5 + 0.5 * sin(TIME * 6.2 + cell_world.x * 0.55 + cell_world.y * 0.4);
		pulse = mix(0.75, 1.55, wave) * global_pulse_boost;
	} else if (style_tag >= 2.5 && style_tag < 3.5) {
		// Weak-Point Core: unmistakable high-energy neon plasma beacon
		rough = 0.12;
		metal = 0.30;
		float wave = 0.5 + 0.5 * sin(TIME * 8.4 + cell_world.x * 0.35 - cell_world.y * 0.35);
		pulse = mix(1.05, 2.05, wave) * global_pulse_boost;
	} else if (style_tag >= 3.5) {
		// Indestructible obsidian frame: dark matte carbon-steel with cool rim sheen
		rough = 0.42;
		metal = 0.72;
		rim_boost = 0.55;
	}

	v_mat_params = vec4(rough, metal, pulse, rim_boost);
}

void fragment() {
	vec3 base_col = v_color.rgb;
	float emissive_strength = max(0.0, v_custom.r);
	float damage_ratio = clamp(v_custom.g, 0.0, 1.0);
	float hit_flash = clamp(v_custom.b, 0.0, 1.0);
	float style_tag = v_custom.a;

	float rough = v_mat_params.x;
	float metal = v_mat_params.y;
	float pulse = v_mat_params.z;
	float rim_boost = v_mat_params.w;

	// Pre-normalized local coordinates on the cube face [0..1] (zero fragment division)
	vec3 p = abs(v_norm_pos);
	float m1 = max(p.x, max(p.y, p.z));
	float m3 = min(p.x, min(p.y, p.z));
	float m2 = p.x + p.y + p.z - m1 - m3;
	// On any cube face, m1 ~= 1.0 while (m2, m3) are the two in-face coordinates [0..1]

	// Crisp machined bevel highlight & inner micro-groove
	float edge_band = smoothstep(1.0 - bevel_width, 0.99, m2);
	float inner_groove = smoothstep(0.68, 0.77, m2) * (1.0 - smoothstep(0.77, 0.85, m2));

	// Base bevel & face shading
	vec3 col = base_col;
	col = mix(col, col * 1.32 + vec3(0.08), edge_band * 0.78);
	col = mix(col, col * 0.68, inner_groove * 0.52);
	col = mix(col, col + vec3(0.08, 0.12, 0.20), edge_band * rim_boost);

	vec3 emit_col = base_col;

	// Distinct procedural surface detailing by brick class (coherent per-instance branches)
	if (style_tag > 0.5 && style_tag < 1.5) {
		// ARMORED: reinforced outer steel plate border + 4 corner rivets
		float plate_rim = smoothstep(0.72, 0.79, m2);
		float rivet_d = length(vec2(m2 - 0.64, m3 - 0.64));
		float rivet = 1.0 - smoothstep(0.06, 0.11, rivet_d);
		col = mix(col * 0.86, col * 1.18 + vec3(0.05), plate_rim);
		col = mix(col, vec3(0.92, 0.96, 1.0), rivet * 0.65);
		rough = mix(rough, 0.12, rivet * 0.6);
	} else if (style_tag >= 1.5 && style_tag < 2.5) {
		// EXPLOSIVE: high-contrast warning hazard cross + glowing ember heart
		float center_mask = 1.0 - smoothstep(0.24, 0.54, m2);
		float cross_band = 1.0 - smoothstep(0.11, 0.18, m3);
		float hazard_ring = smoothstep(0.56, 0.64, m2) * (1.0 - smoothstep(0.70, 0.78, m2));
		col = mix(col, col * 0.28, hazard_ring * 0.82);
		emit_col = mix(base_col, vec3(1.0, 0.82, 0.22), max(center_mask * 0.85, cross_band * 0.45));
		emissive_strength = max(emissive_strength, 0.75 + center_mask * 1.25 + cross_band * 0.35);
	} else if (style_tag >= 2.5 && style_tag < 3.5) {
		// WEAK-POINT CORE: blazing white-hot plasma diamond + intense outer neon aura
		float diamond = m2 + m3;
		float core_diamond = 1.0 - smoothstep(0.42, 0.72, diamond);
		float outer_aura = smoothstep(0.76, 0.96, m2);
		col = mix(base_col, vec3(1.0, 0.97, 1.0), core_diamond * 0.85);
		emit_col = mix(base_col, vec3(1.0, 0.96, 1.0), core_diamond * 0.88);
		emissive_strength = max(emissive_strength, 1.85 + core_diamond * 2.1 + outer_aura * 0.95);
	} else if (style_tag >= 3.5) {
		// INDESTRUCTIBLE: recessed dark carbon-obsidian center plate
		float inner_plate = 1.0 - smoothstep(0.60, 0.72, m2);
		col = mix(col, col * 0.52, inner_plate * 0.75);
	}

	// Procedural glowing surface fractures when damaged (coherent skip on undamaged bricks)
	float crack_glow = 0.0;
	if (damage_ratio > 0.01) {
		vec3 cp = v_norm_pos * (13.5 * half_extent) + v_crack_seed;
		float f1 = abs(sin(cp.x * 1.7 + sin(cp.y * 2.3 + cp.z * 1.1)));
		float f2 = abs(sin(cp.y * 1.9 - cos(cp.z * 2.1 - cp.x * 1.4)));
		float ridge = min(f1, f2);
		float crack_thresh = mix(0.07, 0.28, damage_ratio);
		float crack_mask = 1.0 - smoothstep(crack_thresh * 0.35, crack_thresh, ridge);
		col = mix(col, col * 0.14, crack_mask * 0.95);
		rough = mix(rough, 0.88, crack_mask * 0.75);
		crack_glow = crack_mask * (0.45 + damage_ratio * 1.35);
	}

	// Punchy hit-flash whiteout
	vec3 final_albedo = mix(col, vec3(1.0), hit_flash * 0.92);
	vec3 final_emission = emit_col * (emissive_strength * pulse);
	final_emission += mix(vec3(1.0, 0.65, 0.18), vec3(1.0, 0.92, 0.65), damage_ratio) * crack_glow;
	final_emission += vec3(2.1, 2.15, 2.25) * hit_flash;

	ALBEDO = final_albedo;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.62;
	EMISSION = final_emission;
}
