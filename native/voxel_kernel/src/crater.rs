//! Jagged Multi-Voxel Crater Carving with 3D Lattice Noise, Material Hardness Attenuation,
//! and Charred Black Soot Rim Painting (0..=3).

pub const BRICK_KIND_EXPLOSIVE: u8 = 3;
pub const BRICK_KIND_INDESTRUCTIBLE: u8 = 5;
pub const FLAG_SHIELDED: u8 = 8;
pub const ELEM_LIGHTNING: u8 = 3;

/// Output summary returned to GDScript without per-voxel Dictionary overhead.
#[derive(Debug, Default)]
pub struct CraterOutput {
    pub destroyed_indices: Vec<i32>,
    pub destroyed_mats: Vec<u8>,
    pub damaged_indices: Vec<i32>,
    pub soot_indices: Vec<i32>,
    pub triggered_explosives: Vec<i32>,
    pub support_seeds: Vec<i32>,
    pub dirty_chunks: Vec<i32>,
}

/// Fast deterministic 3D integer hash in `[0.0, 1.0]`.
#[inline]
fn hash3_f32(x: i32, y: i32, z: i32, seed: i32) -> f32 {
    let mut h = x
        .wrapping_mul(374_761_393)
        .wrapping_add(y.wrapping_mul(668_265_263))
        .wrapping_add(z.wrapping_mul(2_147_483_647))
        .wrapping_add(seed.wrapping_mul(1_274_126_177));
    h = (h ^ (h >> 13)).wrapping_mul(1_274_126_177);
    h ^= h >> 16;
    ((h as u32) & 0x00FF_FFFF) as f32 * (1.0 / 16_777_215.0)
}

#[inline]
fn smoothstep01(t: f32) -> f32 {
    t * t * (3.0 - 2.0 * t)
}

/// Trilinear 3D value noise in `[-1.0, 1.0]` on a lattice scaled by `scale`.
fn value_noise_3d(x: f32, y: f32, z: f32, seed: i32) -> f32 {
    let ix = x.floor() as i32;
    let iy = y.floor() as i32;
    let iz = z.floor() as i32;
    let fx = smoothstep01(x - ix as f32);
    let fy = smoothstep01(y - iy as f32);
    let fz = smoothstep01(z - iz as f32);

    let c000 = hash3_f32(ix, iy, iz, seed);
    let c100 = hash3_f32(ix + 1, iy, iz, seed);
    let c010 = hash3_f32(ix, iy + 1, iz, seed);
    let c110 = hash3_f32(ix + 1, iy + 1, iz, seed);
    let c001 = hash3_f32(ix, iy, iz + 1, seed);
    let c101 = hash3_f32(ix + 1, iy, iz + 1, seed);
    let c011 = hash3_f32(ix, iy + 1, iz + 1, seed);
    let c111 = hash3_f32(ix + 1, iy + 1, iz + 1, seed);

    let x00 = c000 + (c100 - c000) * fx;
    let x10 = c010 + (c110 - c010) * fx;
    let x01 = c001 + (c101 - c001) * fx;
    let x11 = c011 + (c111 - c011) * fx;

    let y0 = x00 + (x10 - x00) * fy;
    let y1 = x01 + (x11 - x01) * fy;

    (y0 + (y1 - y0) * fz) * 2.0 - 1.0
}

/// 2-octave jagged rock/masonry blast warp in `[-0.28, +0.28]`.
#[inline]
fn crater_noise(x: i32, y: i32, z: i32, seed: i32) -> f32 {
    let xf = x as f32;
    let yf = y as f32;
    let zf = z as f32;
    let n1 = value_noise_3d(xf * 0.42, yf * 0.42, zf * 0.42, seed);
    let n2 = value_noise_3d(xf * 0.95, yf * 0.95, zf * 0.95, seed.wrapping_add(97));
    (n1 * 0.68 + n2 * 0.32) * 0.28
}

#[inline]
fn mark_chunk_and_borders(
    x: usize,
    y: usize,
    z: usize,
    chunks_x: usize,
    chunks_y: usize,
    chunks_z: usize,
    chunk_dirty: &mut [u8],
) {
    let cx = x >> 4;
    let cy = y >> 4;
    let cz = z >> 4;
    let c_stride_z = chunks_x * chunks_y;

    let mut mark = |mx: usize, my: usize, mz: usize| {
        if mx < chunks_x && my < chunks_y && mz < chunks_z {
            let ci = mx + chunks_x * my + c_stride_z * mz;
            if let Some(slot) = chunk_dirty.get_mut(ci) {
                *slot = 1;
            }
        }
    };

    mark(cx, cy, cz);
    let lx = x & 15;
    let ly = y & 15;
    let lz = z & 15;
    if lx == 0 && cx > 0 {
        mark(cx - 1, cy, cz);
    } else if lx == 15 && cx + 1 < chunks_x {
        mark(cx + 1, cy, cz);
    }
    if ly == 0 && cy > 0 {
        mark(cx, cy - 1, cz);
    } else if ly == 15 && cy + 1 < chunks_y {
        mark(cx, cy + 1, cz);
    }
    if lz == 0 && cz > 0 {
        mark(cx, cy, cz - 1);
    } else if lz == 15 && cz + 1 < chunks_z {
        mark(cx, cy, cz + 1);
    }
}

/// Carves a jagged, hardness-aware crater and paints a charred black soot rim (0..=3)
/// directly in-place on `materials`, `hp`, and `soot`.
#[allow(clippy::too_many_arguments)]
#[must_use]
pub fn carve_crater_in_place(
    width: usize,
    height: usize,
    depth: usize,
    center_x: f32,
    center_y: f32,
    center_z: f32,
    radius: f32,
    power: f32,
    element: u8,
    seed: i32,
    materials: &mut [u8],
    hp: &mut [u8],
    soot: &mut [u8],
    flags: &[u8],
    mat_kind: &[u8],
    mat_hardness: &[u8],
) -> CraterOutput {
    let mut out = CraterOutput::default();
    if width == 0 || height == 0 || depth == 0 || radius <= 0.05 {
        return out;
    }

    let stride_z = width * height;
    let total = stride_z * depth;
    if materials.len() < total || hp.len() < total || soot.len() < total {
        return out;
    }

    let chunks_x = width.div_ceil(16);
    let chunks_y = height.div_ceil(16);
    let chunks_z = depth.div_ceil(16);
    let mut chunk_dirty = vec![0u8; chunks_x * chunks_y * chunks_z];

    let soot_rim = 1.85f32;
    let outer_r = radius + soot_rim;
    let outer_r_ceil = outer_r.ceil() as i32;

    let min_x = (center_x.floor() as i32 - outer_r_ceil).max(0) as usize;
    let max_x = (center_x.ceil() as i32 + outer_r_ceil).min(width as i32 - 1) as usize;
    let min_y = (center_y.floor() as i32 - outer_r_ceil).max(0) as usize;
    let max_y = (center_y.ceil() as i32 + outer_r_ceil).min(height as i32 - 1) as usize;
    let min_z = (center_z.floor() as i32 - outer_r_ceil).max(0) as usize;
    let max_z = (center_z.ceil() as i32 + outer_r_ceil).min(depth as i32 - 1) as usize;

    if min_x > max_x || min_y > max_y || min_z > max_z {
        return out;
    }

    let inv_r = 1.0 / radius.max(0.1);
    let pierce_shield = element == ELEM_LIGHTNING;

    for z in min_z..=max_z {
        let dz = z as f32 + 0.5 - center_z;
        let dz_sq = dz * dz;
        let z_off = z * stride_z;

        for y in min_y..=max_y {
            let dy = y as f32 + 0.5 - center_y;
            let dyz_sq = dz_sq + dy * dy;
            if dyz_sq > (outer_r + 1.0) * (outer_r + 1.0) {
                continue;
            }
            let row_off = z_off + y * width;

            for x in min_x..=max_x {
                let idx = row_off + x;
                let mat_id = materials[idx];
                if mat_id == 0 {
                    continue;
                }

                let dx = x as f32 + 0.5 - center_x;
                let dist_sq = dyz_sq + dx * dx;
                if dist_sq > (outer_r + 0.8) * (outer_r + 0.8) {
                    continue;
                }

                let dist = dist_sq.sqrt();
                let warp = crater_noise(x as i32, y as i32, z as i32, seed);
                let d_eff = dist * (1.0 + warp);
                if d_eff > outer_r {
                    continue;
                }

                let kind = mat_kind.get(mat_id as usize).copied().unwrap_or(1);
                let hardness = mat_hardness.get(mat_id as usize).copied().unwrap_or(3).max(1);
                let fl = flags.get(idx).copied().unwrap_or(0);
                let shielded = (fl & FLAG_SHIELDED) != 0 && !pierce_shield;

                // Indestructible bedrock/obsidian or shielded bricks cannot break, only char.
                if kind == BRICK_KIND_INDESTRUCTIBLE || hardness == 255 || shielded {
                    let rim_t = (1.0 - (d_eff / outer_r)).clamp(0.0, 1.0);
                    let add_soot = (rim_t * 3.2).round() as u8;
                    if add_soot > 0 {
                        let next_soot = soot[idx].saturating_add(add_soot).min(3);
                        if next_soot != soot[idx] {
                            soot[idx] = next_soot;
                            out.soot_indices.push(idx as i32);
                            mark_chunk_and_borders(
                                x,
                                y,
                                z,
                                chunks_x,
                                chunks_y,
                                chunks_z,
                                &mut chunk_dirty,
                            );
                        }
                    }
                    continue;
                }

                if d_eff <= radius {
                    let norm_d = (d_eff * inv_r).clamp(0.0, 1.0);
                    let impulse = power * (1.0 - norm_d.powf(1.55));
                    let cur_hp = hp[idx].max(1) as f32;
                    let resistance = cur_hp * (hardness as f32) * 0.48;
                    let is_explosive = kind == BRICK_KIND_EXPLOSIVE;

                    if is_explosive || impulse >= resistance {
                        materials[idx] = 0;
                        hp[idx] = 0;
                        soot[idx] = 0;
                        out.destroyed_indices.push(idx as i32);
                        out.destroyed_mats.push(mat_id);
                        if is_explosive {
                            out.triggered_explosives.push(idx as i32);
                        }
                        mark_chunk_and_borders(
                            x,
                            y,
                            z,
                            chunks_x,
                            chunks_y,
                            chunks_z,
                            &mut chunk_dirty,
                        );
                    } else if impulse > resistance * 0.25 {
                        let dmg = ((impulse / (hardness as f32 * 0.48)).floor() as u8).max(1);
                        let next_hp = hp[idx].saturating_sub(dmg).max(1);
                        hp[idx] = next_hp;
                        soot[idx] = soot[idx].saturating_add(2).min(3);
                        out.damaged_indices.push(idx as i32);
                        out.soot_indices.push(idx as i32);
                        mark_chunk_and_borders(
                            x,
                            y,
                            z,
                            chunks_x,
                            chunks_y,
                            chunks_z,
                            &mut chunk_dirty,
                        );
                    } else {
                        let next_soot = soot[idx].saturating_add(1).min(3);
                        if next_soot != soot[idx] {
                            soot[idx] = next_soot;
                            out.soot_indices.push(idx as i32);
                            mark_chunk_and_borders(
                                x,
                                y,
                                z,
                                chunks_x,
                                chunks_y,
                                chunks_z,
                                &mut chunk_dirty,
                            );
                        }
                    }
                } else {
                    // Outer scorch rim (radius < d_eff <= outer_r): charred black soot transition.
                    let rim_frac = (1.0 - (d_eff - radius) / soot_rim).clamp(0.0, 1.0);
                    let target_soot = if rim_frac > 0.65 {
                        3u8
                    } else if rim_frac > 0.30 {
                        2u8
                    } else {
                        1u8
                    };
                    if target_soot > soot[idx] {
                        soot[idx] = target_soot;
                        out.soot_indices.push(idx as i32);
                        mark_chunk_and_borders(
                            x,
                            y,
                            z,
                            chunks_x,
                            chunks_y,
                            chunks_z,
                            &mut chunk_dirty,
                        );
                    }
                }
            }
        }
    }

    // Collect surviving 6-neighbors around destroyed cavity as structural collapse BFS seeds.
    if !out.destroyed_indices.is_empty() {
        let mut seed_seen = vec![0u8; total];
        for &d_idx in &out.destroyed_indices {
            let i = d_idx as usize;
            let z = i / stride_z;
            let rem = i - z * stride_z;
            let y = rem / width;
            let x = rem - y * width;

            let neighbors = [
                (x > 0).then(|| i - 1),
                (x + 1 < width).then(|| i + 1),
                (y > 0).then(|| i - width),
                (y + 1 < height).then(|| i + width),
                (z > 0).then(|| i - stride_z),
                (z + 1 < depth).then(|| i + stride_z),
            ];
            for n_opt in neighbors.into_iter().flatten() {
                if materials[n_opt] != 0 && seed_seen[n_opt] == 0 {
                    seed_seen[n_opt] = 1;
                    out.support_seeds.push(n_opt as i32);
                }
            }
        }
    }

    for (ci, &dirty) in chunk_dirty.iter().enumerate() {
        if dirty != 0 {
            out.dirty_chunks.push(ci as i32);
        }
    }

    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn crater_carves_wood_deeper_than_steel_and_chars_bedrock() {
        let (w, h, d) = (16, 16, 16);
        let total = w * h * d;
        let mut mats = vec![0u8; total];
        let mut hp = vec![0u8; total];
        let mut soot = vec![0u8; total];
        let flags = vec![0u8; total];

        // mat 1 = bedrock (indestr), mat 2 = wood (hardness 2, hp 1), mat 3 = steel (hardness 9, hp 3)
        let mat_kind = [0u8, BRICK_KIND_INDESTRUCTIBLE, 1, 2];
        let mat_hardness = [0u8, 255, 2, 9];

        for z in 0..d {
            for x in 0..w {
                let floor_idx = x + (w * h) * z; // y = 0 bedrock
                mats[floor_idx] = 1;
                hp[floor_idx] = 255;
                for y in 1..8 {
                    let i = x + w * y + (w * h) * z;
                    if x < 8 {
                        mats[i] = 2; // wood on left
                        hp[i] = 1;
                    } else {
                        mats[i] = 3; // steel on right
                        hp[i] = 3;
                    }
                }
            }
        }

        let res = carve_crater_in_place(
            w,
            h,
            d,
            8.0,
            2.0,
            8.0,
            5.0,
            9.0,
            0,
            42,
            &mut mats,
            &mut hp,
            &mut soot,
            &flags,
            &mat_kind,
            &mat_hardness,
        );

        let wood_broken = res.destroyed_mats.iter().filter(|&&m| m == 2).count();
        let steel_broken = res.destroyed_mats.iter().filter(|&&m| m == 3).count();
        assert!(wood_broken > steel_broken * 2, "wood={wood_broken}, steel={steel_broken}");
        // Bedrock directly underneath must stay intact and get charred.
        assert_eq!(mats[8 + (w * h) * 8], 1);
        assert!(soot[8 + (w * h) * 8] >= 2);
        assert!(!res.dirty_chunks.is_empty());
    }
}
