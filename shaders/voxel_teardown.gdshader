shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert, specular_schlick_ggx;

// Sunlit Teardown / MagicaVoxel spatial shader
// Consumes:
//   COLOR   = vec4(base_albedo_rgb, baked_4corner_ao)
//   CUSTOM0 = RGBA8_UNORM:
//     r = mat_style (0..15)
//     g = (soot_4b << 4) | damage_4b
//     b = (emissive_4b << 4) | (shielded_1b << 3) | elem_status_3b
//     a = micro_seed
//
// Compatible with 16^3 greedy-meshed chunks (world-space voxel quantization)
// AND moving articulated voxel rigs (local-space voxel quantization + Bayer dither).

uniform vec3 u_grid_origin = vec3(-15.0, 0.0, -48.0);
uniform float u_voxel_size = 0.46875;
uniform float u_inv_voxel_size = 2.1333333;
uniform bool u_use_local_voxel_space = false;
uniform float u_dither_alpha = 1.0;
uniform float u_bevel_strength = 0.38;
uniform float u_ao_strength = 1.0;
uniform float u_global_pulse = 1.0;
uniform int u_hit_flash_count = 0;
uniform vec4 u_hit_flashes[8]; // xyz = world cell center, w = intensity (0..1)

varying vec4 v_color;               // rgb = base albedo, a = baked 4-corner AO
varying vec3 v_sample_pos;          // continuous voxel-space coordinate
varying vec3 v_world_pos;
varying flat vec3 v_space_normal;   // face normal in voxel coordinate space
varying flat vec3 v_world_normal;
varying flat int v_style;
varying flat float v_damage;
varying flat float v_soot;
varying flat int v_elem;
varying flat float v_shielded;
varying flat float v_emissive;
varying flat float v_seed;

// Fast deterministic 3D integer hash -> [0, 1]
float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

float bayer4x4(ivec2 px) {
	int idx = (px.y & 3) * 4 + (px.x & 3);
	const float M[16] = float[16](
		0.0625, 0.5625, 0.1875, 0.6875,
		0.8125, 0.3125, 0.9375, 0.4375,
		0.2500, 0.7500, 0.1250, 0.6250,
		1.0000, 0.5000, 0.8750, 0.3750
	);
	return M[idx];
}

void vertex() {
	v_color = COLOR;

	// Unpack CUSTOM0 RGBA8_UNORM bytes cleanly
	uint r_byte = uint(clamp(round(CUSTOM0.r * 255.0), 0.0, 255.0));
	uint g_byte = uint(clamp(round(CUSTOM0.g * 255.0), 0.0, 255.0));
	uint b_byte = uint(clamp(round(CUSTOM0.b * 255.0), 0.0, 255.0));

	v_style = int(r_byte & 31u);
	v_damage = float(g_byte & 15u) * (1.0 / 15.0);
	v_soot = float((g_byte >> 4u) & 15u) * (1.0 / 15.0);
	v_elem = int(b_byte & 7u);
	v_shielded = float((b_byte >> 3u) & 1u);
	v_emissive = float((b_byte >> 4u) & 15u) * 0.30; // 0.0 .. 4.5
	v_seed = CUSTOM0.a;

	vec3 world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_world_pos = world_p;
	v_world_normal = world_n;

	float inv_vs = 1.0 / max(u_voxel_size, 0.005);
	if (u_use_local_voxel_space) {
		v_space_normal = normalize(NORMAL);
		v_sample_pos = VERTEX * inv_vs;
	} else {
		float world_inv = (abs(u_voxel_size * u_inv_voxel_size - 1.0) < 0.01) ? u_inv_voxel_size : inv_vs;
		v_space_normal = world_n;
		v_sample_pos = (world_p - u_grid_origin) * world_inv;
	}
}

void fragment() {
	// Optional 4x4 Bayer screen-door proximity dither (zero cost when alpha >= 0.995)
	if (u_dither_alpha < 0.995) {
		if (u_dither_alpha <= bayer4x4(ivec2(FRAGCOORD.xy))) {
			discard;
		}
	}

	// Shift slightly inward along -NORMAL to avoid boundary precision flicker on greedy quads
	vec3 shifted = v_sample_pos - v_space_normal * 0.015;
	vec3 cell_id = floor(shifted);
	vec3 cell_f = fract(shifted);

	// Extract the two in-face coordinates [0..1] for crisp micro-chamfer / sub-voxel detailing
	vec3 abs_n = abs(v_space_normal);
	vec2 f_uv;
	if (abs_n.y > 0.5) {
		f_uv = cell_f.xz;
	} else if (abs_n.x > 0.5) {
		f_uv = cell_f.zy;
	} else {
		f_uv = cell_f.xy;
	}
	vec2 edge_dist = min(f_uv, 1.0 - f_uv);
	float min_edge = min(edge_dist.x, edge_dist.y);
	float micro_seam = 1.0 - smoothstep(0.0, 0.065, min_edge);
	float corner_lip = smoothstep(0.04, 0.11, min_edge) * (1.0 - smoothstep(0.11, 0.18, min_edge));

	// Per-voxel deterministic speckle (works across greedy-merged slabs!)
	vec3 rnd = hash33(cell_id + vec3(v_seed * 17.0));
	float val_jit = (rnd.x - 0.5);
	float hue_jit = (rnd.y - 0.5);

	vec3 col = v_color.rgb;
	float raw_ao = clamp(v_color.a, 0.08, 1.0);
	float ao = mix(1.0, pow(raw_ao, 1.65), u_ao_strength);

	// High-contrast Teardown directional balance + deeper interior cavity & cool crevice tint
	float underside_dark = mix(1.0, 0.62, clamp(-v_world_normal.y, 0.0, 1.0));
	float cavity_dark = mix(0.68, 1.0, smoothstep(0.15, 0.75, raw_ao));
	vec3 crevice_tint = mix(vec3(0.86, 0.92, 1.04), vec3(1.0), smoothstep(0.15, 0.75, raw_ao));
	float dir_shade = (1.0 + v_world_normal.y * 0.11 - abs(v_world_normal.x) * 0.05) * underside_dark * cavity_dark;

	// Matte-first physical defaults (zero plastic shine)
	float rough = 0.84;
	float metal = 0.02;
	float spec = 0.22;
	float emit_power = v_emissive;
	vec3 emit_col = col;
	bool immune_to_soot = false;

	// Distinct material surface finishes by mat_style
	if (v_style == 0) {
		// STONE / COBBLESTONE / BRICK MASONRY
		rough = clamp(0.82 + val_jit * 0.10, 0.70, 0.94);
		spec = 0.20;
		col *= (1.0 + val_jit * 0.14);
		col += vec3(hue_jit * 0.03, hue_jit * 0.015, -hue_jit * 0.025);
		// Faint recessed mortar micro-seam
		col *= (1.0 - micro_seam * 0.14 * u_bevel_strength);
	} else if (v_style == 1) {
		// TURF / GRASS / DIRT / SOIL / SNOW
		rough = clamp(0.92 + val_jit * 0.06, 0.84, 0.98);
		spec = 0.12;
		// Subtle organic value + warm/cool botanical speckle
		col *= (1.0 + val_jit * 0.16);
		col += vec3(hue_jit * 0.025, hue_jit * 0.04, -hue_jit * 0.015);
		// Very gentle soil seam (reads as natural earth, not tiles)
		col *= (1.0 - micro_seam * 0.07 * u_bevel_strength);
	} else if (v_style == 2) {
		// WOOD / TIMBER / DARK OAK
		rough = clamp(0.75 + val_jit * 0.10, 0.62, 0.88);
		spec = 0.24;
		// Quantized directional wood grain bands
		float grain_coord = (abs_n.y > 0.5) ? (f_uv.x * 4.0) : (f_uv.y * 4.0);
		float grain = hash31(vec3(floor(grain_coord), cell_id.y, cell_id.x + cell_id.z));
		col *= (1.0 + (grain - 0.5) * 0.16 + val_jit * 0.08);
		col *= (1.0 - micro_seam * 0.12 * u_bevel_strength);
	} else if (v_style == 3) {
		// METAL / STEEL REBAR / ARMORED STEEL
		rough = clamp(0.30 + val_jit * 0.12, 0.18, 0.46);
		metal = 0.86;
		spec = 0.58;
		col *= (1.0 + val_jit * 0.08);
		// Crisp machined steel chamfer highlight
		col += vec3(0.05, 0.06, 0.08) * corner_lip * u_bevel_strength;
		col *= (1.0 - micro_seam * 0.22 * u_bevel_strength);
	} else if (v_style == 4) {
		// GLASS / ICE / CRYSTAL / PRISM
		rough = 0.09;
		metal = 0.12;
		spec = 0.78;
		float ndv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
		float fres = pow(1.0 - ndv, 3.0);
		col = mix(col, vec3(0.86, 0.96, 1.0), fres * 0.52);
		col += vec3(0.14, 0.18, 0.22) * micro_seam;
		emit_col = mix(col, vec3(0.75, 0.95, 1.0), 0.4);
	} else if (v_style == 5) {
		// EXPLOSIVE / FUEL BARREL / PROPANE SILO
		rough = 0.34;
		metal = 0.32;
		spec = 0.45;
		float band = step(0.34, f_uv.y) * (1.0 - step(0.66, f_uv.y));
		float pulse = 0.5 + 0.5 * sin(TIME * 6.5 + cell_id.x * 0.7 + cell_id.z * 0.7);
		col = mix(col, col * 0.38, (1.0 - band) * 0.35);
		emit_col = mix(col, vec3(1.0, 0.82, 0.22), 0.55);
		emit_power = max(emit_power, (0.55 + band * 0.75) * mix(0.75, 1.35, pulse) * u_global_pulse);
	} else if (v_style == 6) {
		// WEAK-POINT CORE (Always vivid, soot-immune high-contrast landmark!)
		immune_to_soot = true;
		rough = 0.10;
		metal = 0.25;
		spec = 0.75;
		vec2 centered = abs(f_uv - 0.5) * 2.0;
		float diamond = centered.x + centered.y;
		float heart = 1.0 - smoothstep(0.45, 0.82, diamond);
		float pulse = 0.5 + 0.5 * sin(TIME * 8.2 + cell_id.x * 0.5 - cell_id.y * 0.5);
		col = mix(col, vec3(1.0, 0.97, 1.0), heart * 0.80);
		emit_col = mix(v_color.rgb, vec3(1.0, 0.96, 1.0), heart * 0.82);
		emit_power = max(emit_power, (2.6 + heart * 1.9) * mix(0.88, 1.28, pulse) * u_global_pulse);
	} else if (v_style == 7) {
		// INDESTRUCTIBLE BEDROCK / OBSIDIAN FRAME
		rough = 0.88;
		metal = 0.16;
		spec = 0.24;
		col *= (1.0 + val_jit * 0.10);
		col *= (1.0 - micro_seam * 0.18 * u_bevel_strength);
	} else if (v_style == 8) {
		// REINFORCED 5-HP CONCRETE / MASONRY WITH REBAR RIBS
		rough = 0.76;
		metal = 0.24;
		spec = 0.32;
		float rib = step(0.82, max(abs(f_uv.x - 0.5) * 2.0, abs(f_uv.y - 0.5) * 2.0));
		col = mix(col * (1.0 + val_jit * 0.10), col * 0.62, rib * 0.55);
		metal = mix(metal, 0.78, rib);
		rough = mix(rough, 0.32, rib);
	} else if (v_style == 9) {
		// SHIELD GEN / LOCK NODE / VAULT GATE
		rough = 0.28;
		metal = 0.78;
		spec = 0.55;
		float frame = step(0.76, max(abs(f_uv.x - 0.5) * 2.0, abs(f_uv.y - 0.5) * 2.0));
		float pulse = 0.5 + 0.5 * sin(TIME * 5.2 + cell_id.x * 0.4);
		col = mix(col * 0.55, col * 1.15, frame);
		emit_col = col;
		emit_power = max(emit_power, (1.0 - frame) * mix(0.85, 1.55, pulse));
	} else if (v_style == 10) {
		// REGEN CRYSTAL
		rough = 0.14;
		metal = 0.15;
		spec = 0.72;
		float facet = hash31(vec3(floor(f_uv * 2.0), cell_id.x + cell_id.z));
		float pulse = 0.5 + 0.5 * sin(TIME * 4.5 + cell_id.y * 0.8);
		col *= (0.90 + facet * 0.24);
		emit_col = mix(col, vec3(0.45, 1.0, 0.85), 0.35);
		emit_power = max(emit_power, mix(0.55, 1.25, pulse));
	} else if (v_style == 11) {
		// ELEMENTAL INFUSER
		immune_to_soot = true;
		rough = 0.18;
		metal = 0.35;
		spec = 0.65;
		float core_box = 1.0 - step(0.58, max(abs(f_uv.x - 0.5) * 2.0, abs(f_uv.y - 0.5) * 2.0));
		float pulse = 0.5 + 0.5 * sin(TIME * 7.0 + cell_id.x);
		col = mix(col * 0.48, mix(col, vec3(1.0), 0.35), core_box);
		emit_col = mix(v_color.rgb, vec3(1.0), core_box * 0.45);
		emit_power = max(emit_power, core_box * mix(1.4, 2.5, pulse));
	} else if (v_style == 12) {
		// BUMPER
		rough = 0.22;
		metal = 0.45;
		spec = 0.68;
		float ring = step(0.42, max(abs(f_uv.x - 0.5) * 2.0, abs(f_uv.y - 0.5) * 2.0))
			* (1.0 - step(0.78, max(abs(f_uv.x - 0.5) * 2.0, abs(f_uv.y - 0.5) * 2.0)));
		col = mix(col, vec3(1.0, 0.96, 0.72), ring * 0.65);
		emit_col = col;
		emit_power = max(emit_power, 0.45 + ring * 0.85);
	} else if (v_style == 13) {
		// ADVERSARIAL MAGMA TURRET
		rough = 0.32;
		metal = 0.82;
		spec = 0.55;
		float vent = 1.0 - step(0.42, max(abs(f_uv.x - 0.5) * 2.0, abs(f_uv.y - 0.5) * 2.0));
		float pulse = 0.5 + 0.5 * sin(TIME * 9.0 + cell_id.x);
		col = mix(col * 0.68, vec3(1.0, 0.42, 0.08), vent);
		emit_col = vec3(1.0, 0.45, 0.08);
		emit_power = max(emit_power, vent * mix(1.4, 2.8, pulse));
	} else if (v_style == 14) {
		// SUPERHEATED MAGMA SLAG (dark basalt crust + glowing molten veins, quenched when FROZEN)
		rough = 0.72;
		metal = 0.18;
		spec = 0.30;
		vec2 qv = floor(f_uv * 4.0);
		float vein_h = hash31(vec3(qv, cell_id.x + cell_id.y * 3.0 + cell_id.z));
		float vein = step(0.68, vein_h);
		float pulse = 0.5 + 0.5 * sin(TIME * 5.5 + vein_h * 6.283);
		if (v_elem == 2) {
			// Quenched/Frozen magma turns brittle pale-blue slag
			col = mix(vec3(0.24, 0.34, 0.42), vec3(0.68, 0.92, 1.0), vein * 0.75);
			rough = 0.15;
		} else {
			col = mix(vec3(0.14, 0.11, 0.12), vec3(1.0, 0.42, 0.08), vein);
			emit_col = vec3(1.0, 0.38, 0.06);
			emit_power = max(emit_power, vein * mix(1.8, 3.3, pulse));
		}
	} else {
		// STYLE 15: CHARACTER / VOXEL RIG (crisp matte-satin MagicaVoxel figure)
		rough = 0.58;
		metal = 0.08;
		spec = 0.28;
		col *= (1.0 + val_jit * 0.05);
		col *= (1.0 - micro_seam * 0.08 * u_bevel_strength);
	}

	// Apply blast-charred crater soot (skips Cores & Infusers)
	if (v_soot > 0.01 && !immune_to_soot) {
		float soot_amt = clamp(v_soot * 1.15, 0.0, 0.94);
		col = mix(col, vec3(0.055, 0.050, 0.052), soot_amt);
		rough = mix(rough, 0.96, soot_amt);
		metal = mix(metal, 0.0, soot_amt);
		spec = mix(spec, 0.08, soot_amt);
		// Faint hot ember lip along high-soot rim edges
		if (v_soot > 0.62) {
			float ember_flicker = 0.5 + 0.5 * sin(TIME * 7.5 + rnd.z * 6.283);
			float rim_ember = micro_seam * smoothstep(0.62, 1.0, v_soot) * ember_flicker;
			emit_col = mix(emit_col, vec3(1.0, 0.34, 0.05), clamp(rim_ember * 2.0, 0.0, 1.0));
			emit_power += rim_ember * 1.1;
		}
	}

	// Procedural quantized damage fractures when HP < max_HP
	vec3 extra_emit = vec3(0.0);
	if (v_damage > 0.02) {
		vec2 qf = floor(f_uv * 5.0) / 5.0;
		float n1 = abs(sin((qf.x + cell_id.x * 0.37) * 9.3 + cos((qf.y + cell_id.y * 0.41) * 8.7)));
		float thresh = mix(0.10, 0.42, v_damage);
		float crack = 1.0 - smoothstep(thresh * 0.4, thresh, n1);
		col = mix(col, vec3(0.04, 0.035, 0.04), crack * 0.92);
		rough = mix(rough, 0.95, crack * 0.8);
		if (v_style == 5 || v_style == 6 || v_style == 13 || v_style == 14) {
			extra_emit += vec3(1.0, 0.58, 0.14) * crack * (0.6 + v_damage * 1.2);
		}
	}

	// Elemental Status Overlays (1 = BURNING, 2 = FROZEN, 3 = SHOCKED, 4 = POISONED)
	if (v_elem == 1) {
		// FIRE: charred edge + animated 4x4 sub-voxel molten ember veins
		vec2 q4 = floor(f_uv * 4.0 + vec2(0.0, floor(TIME * 6.0)));
		float flame_h = hash31(vec3(q4, cell_id.x + cell_id.z));
		float hot = step(0.58, flame_h);
		col = mix(col * 0.45, vec3(1.0, 0.46, 0.08), hot * 0.78);
		extra_emit += vec3(1.0, 0.42, 0.06) * (0.45 + hot * 2.1);
		rough = mix(rough, 0.90, 0.5);
	} else if (v_elem == 2) {
		// FROST: pale cyan crystalline rime creeping from edges + icy gloss
		float frost_rime = clamp(micro_seam * 1.45 + (1.0 - min_edge) * 0.35 + rnd.z * 0.25, 0.0, 1.0);
		col = mix(col, vec3(0.76, 0.96, 1.0), frost_rime * 0.72);
		rough = mix(rough, 0.10, 0.82);
		spec = max(spec, 0.72);
		extra_emit += vec3(0.32, 0.86, 1.0) * (0.28 + micro_seam * 0.45);
	} else if (v_elem == 3) {
		// LIGHTNING: intermittent high-frequency stepped violet-yellow micro-arcs
		float strobe = step(0.62, fract(sin(floor(TIME * 22.0) * 12.9898 + rnd.x * 78.233) * 43758.5453));
		float arc = micro_seam * strobe;
		col = mix(col, vec3(0.82, 0.62, 1.0), 0.22 + arc * 0.5);
		extra_emit += mix(vec3(0.68, 0.32, 1.0), vec3(1.0, 0.95, 0.55), strobe) * (0.35 + arc * 3.0);
	} else if (v_elem == 4) {
		// POISON: animated dripping toxic acid-green corrosive veins + subtle emerald glow
		vec2 drip_q = floor(f_uv * 4.0 + vec2(0.0, -floor(TIME * 4.5)));
		float acid_h = hash31(vec3(drip_q, cell_id.x * 1.7 + cell_id.z * 2.3));
		float vein = step(0.54, acid_h);
		float pulse = 0.65 + 0.35 * sin(TIME * 7.5 + rnd.x * 6.283);
		float seam_acid = clamp(micro_seam * 1.35 + vein * 0.72, 0.0, 1.0);
		col = mix(col * 0.62, vec3(0.20, 0.96, 0.32), seam_acid * 0.78);
		rough = mix(rough, 0.24, seam_acid * 0.7);
		spec = max(spec, 0.45 * seam_acid);
		extra_emit += vec3(0.18, 0.98, 0.30) * (0.32 + vein * 1.55 + micro_seam * 0.65) * pulse;
	}

	// Shielded holographic stepped lattice border
	if (v_shielded > 0.5) {
		float sh_pulse = 0.65 + 0.35 * sin(TIME * 6.0 + cell_id.y * 0.9);
		float grid_rim = max(micro_seam, step(0.72, max(abs(f_uv.x - 0.5) * 2.0, abs(f_uv.y - 0.5) * 2.0)) * 0.35);
		col = mix(col, vec3(0.28, 0.88, 1.0), grid_rim * 0.65);
		extra_emit += vec3(0.18, 0.85, 1.0) * (0.28 + grid_rim * 1.35) * sh_pulse;
	}

	// Zero-rebuild uniform hit-flash highlight (<= 8 active world cells)
	float hit_flash = 0.0;
	if (u_hit_flash_count > 0 && !u_use_local_voxel_space) {
		vec3 cell_center = u_grid_origin + (cell_id + vec3(0.5)) * u_voxel_size;
		float rad_sq = (u_voxel_size * 0.95) * (u_voxel_size * 0.95);
		for (int i = 0; i < 8; i++) {
			if (i >= u_hit_flash_count) {
				break;
			}
			vec3 d = cell_center - u_hit_flashes[i].xyz;
			if (dot(d, d) < rad_sq) {
				hit_flash = max(hit_flash, u_hit_flashes[i].w);
			}
		}
	}

	// Subtle material richness boost + baked 4-corner AO + cool crevice shadow tint
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	vec3 rich_col = clamp(mix(vec3(luma), col, 1.15), vec3(0.0), vec3(1.0));
	vec3 final_albedo = clamp(rich_col * crevice_tint * dir_shade * ao, vec3(0.0), vec3(1.0));
	final_albedo = mix(final_albedo, vec3(1.0, 0.97, 0.90), hit_flash * 0.92);

	vec3 final_emission = emit_col * emit_power + extra_emit;
	final_emission += vec3(2.97, 3.04, 3.17) * hit_flash;

	ALBEDO = final_albedo;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	EMISSION = final_emission;
}
