//! Two-Tier Structural Support, Foundation Shear & Roof Cave-In Collapse Solver.
//!
//! - **Tier 1 (Local Gravity-Biased Ground Probe)**: For each surviving crater-neighbor seed,
//!   runs a downward-first deque search (`-Y` pushed to front) up to `LOCAL_PROBE_CAP`.
//!   Reaching `y == 0` or `FLAG_ANCHOR` proves ground support in `O(height)` steps.
//! - **Tier 2 (Full-Grid Bitset Ground-Up BFS)**: When a component exceeds `LOCAL_PROBE_CAP`
//!   without hitting an anchor, runs a bitset flood from all anchored cells and extracts every
//!   unsupported connected island cleanly.
//! - **Tier 3 (Structural Foundation Shear & One-Sided Roof Cave-In)**: Strictly scoped to
//!   damaged sub-volumes when `seeds` is non-empty (zero false collapses on untouched stages or
//!   intact two-pier arches). Severs overloaded foundation choke points and unbraced cantilevered
//!   roof slabs so damaged buildings collapse as dramatic cohesive sections (`< 2.5 ms` Tier 3).

use std::collections::VecDeque;

pub const FLAG_TERRAIN: u8 = 2;
pub const FLAG_ANCHOR: u8 = 4;

const LOCAL_PROBE_CAP: usize = 16_384;
const MAX_PILLAR_CELLS: usize = 2048;
const MIN_PILLAR_LOAD: f32 = 4.0;
const HOTSPOT_MIN_DIST_SQ: i32 = 9; // >= 3 voxels apart

// Structural shear & one-sided roof cave-in thresholds.
const SHEAR_MIN_STRUCTURAL_SEEDS: usize = 8;
const SHEAR_MIN_NEARBY_SEEDS: usize = 3;
const SHEAR_REGION_PAD_XZ: usize = 15;
const SHEAR_BASE_MAX_Y: usize = 14;
const SHEAR_LOAD_CAPACITY: f32 = 26.0;
const SHEAR_LATERAL_MIN: f32 = 14.0;
const SHEAR_EXTREME_CAPACITY: f32 = 65.0;
const SHEAR_SEED_RADIUS_XZ: i32 = 10;
const SHEAR_SEED_RADIUS_Y: i32 = 7;
const SHEAR_MIN_UNDERCUT_NEARBY: usize = 6;
const SHEAR_MAX_LOCAL_SUPPORT_3X3: u8 = 5;
const ROOF_CAVEIN_MIN_Y: usize = 5;
const ROOF_CAVEIN_MIN_HDIST: u8 = 5;
const ROOF_CAVEIN_SEED_RADIUS_XZ: i32 = 9;
const ROOF_CAVEIN_SEED_RADIUS_Y: i32 = 8;
const ROOF_CAVEIN_BRACE_SCAN: usize = 16;
const ROOF_CAVEIN_MIN_SLAB_CELLS: usize = 16;
const MIN_SHEAR_ISLAND_CELLS: usize = 16;

/// Read-only structural load & keystone leverage snapshot for X-Ray overlay rendering.
#[derive(Debug, Default)]
pub struct StructuralXrayResult {
    pub pillar_cells: Vec<i32>,
    pub pillar_stress: Vec<f32>,
    pub hotspot_cells: Vec<i32>,
    pub hotspot_mass: Vec<i32>,
}

/// Local horizontal sub-box around crater seeds for bounded O(local) structural shear analysis.
#[derive(Clone, Copy)]
struct LocalSubBox {
    x0: usize,
    x1: usize,
    z0: usize,
    z1: usize,
}

impl LocalSubBox {
    #[inline]
    fn lw(&self) -> usize {
        self.x1 - self.x0 + 1
    }

    #[inline]
    fn ld(&self) -> usize {
        self.z1 - self.z0 + 1
    }
}

/// Reusable scratch buffers so structural BFS never allocates on steady ticks.
#[derive(Default)]
pub struct CollapseWorkspace {
    visited_gen: Vec<u32>,
    current_gen: u32,
    supported_bits: Vec<u64>,
    severed_bits: Vec<u64>,
    queue: VecDeque<u32>,
    linear_queue: Vec<u32>,
    component_buf: Vec<i32>,
    xray_dist: Vec<u16>,
    xray_load: Vec<f32>,
    col_support: Vec<u8>,
    col_hdist: Vec<u8>,
    col_queue: Vec<u32>,
    seed_coords: Vec<(i32, i32, i32)>,
    severed_list: Vec<usize>,
    local_solid_buf: Vec<u32>,
}

impl CollapseWorkspace {
    fn ensure_capacity(&mut self, total: usize) {
        if self.visited_gen.len() != total {
            self.visited_gen.resize(total, 0);
            self.current_gen = 1;
        }
        let words = total.div_ceil(64);
        if self.supported_bits.len() != words {
            self.supported_bits.resize(words, 0);
        }
        if self.severed_bits.len() != words {
            self.severed_bits.resize(words, 0);
        }
    }

    #[inline]
    fn next_gen(&mut self) -> u32 {
        self.current_gen = self.current_gen.wrapping_add(1);
        if self.current_gen == 0 {
            self.visited_gen.fill(0);
            self.current_gen = 1;
        }
        self.current_gen
    }

    #[inline]
    fn set_bit(&mut self, idx: usize) {
        if let Some(word) = self.supported_bits.get_mut(idx >> 6) {
            *word |= 1u64 << (idx & 63);
        }
    }

    #[inline]
    fn get_bit(&self, idx: usize) -> bool {
        self.supported_bits
            .get(idx >> 6)
            .is_some_and(|&word| (word & (1u64 << (idx & 63))) != 0)
    }

    #[inline]
    fn set_severed(&mut self, idx: usize) {
        if let Some(word) = self.severed_bits.get_mut(idx >> 6) {
            let mask = 1u64 << (idx & 63);
            if (*word & mask) == 0 {
                *word |= mask;
                self.severed_list.push(idx);
            }
        }
    }

    #[inline]
    fn is_severed(&self, idx: usize) -> bool {
        self.severed_bits
            .get(idx >> 6)
            .is_some_and(|&word| (word & (1u64 << (idx & 63))) != 0)
    }

    fn clear_severed(&mut self) {
        for &idx in &self.severed_list {
            if let Some(word) = self.severed_bits.get_mut(idx >> 6) {
                *word &= !(1u64 << (idx & 63));
            }
        }
        self.severed_list.clear();
    }

    /// Finds all detached voxel islands unsupported by `y == 0` or `FLAG_ANCHOR`, plus
    /// foundation-sheared upper sections and one-sided roof cave-ins when `seeds` is non-empty.
    ///
    /// Returns up to `max_islands` connected components (sorted largest-first so mega-towers
    /// get priority in the `FallingBodyPool`).
    #[must_use]
    pub fn find_detached_islands(
        &mut self,
        dims: [usize; 3],
        materials: &[u8],
        flags: &[u8],
        seeds: &[i32],
        max_islands: usize,
    ) -> Vec<Vec<i32>> {
        let [width, height, depth] = dims;
        let mut islands: Vec<Vec<i32>> = Vec::new();
        if width == 0 || height == 0 || depth == 0 || max_islands == 0 {
            return islands;
        }

        let stride_z = width * height;
        let total = stride_z * depth;
        if materials.len() < total || flags.len() < total {
            return islands;
        }
        self.ensure_capacity(total);

        let needs_global = if seeds.is_empty() {
            true
        } else {
            self.run_tier1_probes(width, height, depth, materials, flags, seeds, &mut islands)
        };

        if needs_global {
            islands = self.run_global_bitset_bfs(width, height, depth, materials, flags);
        }

        // Structural Foundation Shear & One-Sided Roof Cave-In strictly triggered ONLY when
        // damage `seeds` are present (zero self-collapse on untouched stages or empty-seed checks).
        if !seeds.is_empty() {
            let detached_gen = self.next_gen();
            for comp in &islands {
                for &ci in comp {
                    if ci >= 0 && (ci as usize) < total {
                        self.visited_gen[ci as usize] = detached_gen;
                    }
                }
            }
            self.run_structural_shear_and_cavein(
                dims,
                materials,
                flags,
                seeds,
                detached_gen,
                &mut islands,
            );
        }

        // Largest detached islands first so mega-towers claim FallingBodyPool slots first.
        islands.sort_unstable_by_key(|c| std::cmp::Reverse(c.len()));
        if islands.len() > max_islands {
            islands.truncate(max_islands);
        }
        islands
    }

    /// Runs Tier 1 gravity-biased local probes from `seeds`. Returns `true` if global BFS is needed.
    #[allow(clippy::too_many_arguments)]
    fn run_tier1_probes(
        &mut self,
        width: usize,
        height: usize,
        depth: usize,
        materials: &[u8],
        flags: &[u8],
        seeds: &[i32],
        islands: &mut Vec<Vec<i32>>,
    ) -> bool {
        let stride_z = width * height;
        let total = stride_z * depth;
        let global_seen_gen = self.next_gen();
        let grounded_gen = self.next_gen();

        for &raw_seed in seeds {
            if raw_seed < 0 || raw_seed as usize >= total {
                continue;
            }
            let start = raw_seed as usize;
            if materials[start] == 0 {
                continue;
            }
            let start_gen = self.visited_gen[start];
            if start_gen == global_seen_gen || start_gen == grounded_gen {
                continue;
            }

            let start_y = (start % stride_z) / width;
            if start_y == 0 || (flags[start] & FLAG_ANCHOR) != 0 {
                self.visited_gen[start] = grounded_gen;
                continue;
            }

            let probe_gen = self.next_gen();
            self.queue.clear();
            self.component_buf.clear();
            self.queue.push_back(start as u32);
            self.visited_gen[start] = probe_gen;

            let mut grounded = false;
            let mut exceeded_cap = false;

            while let Some(curr_u32) = self.queue.pop_front() {
                let curr = curr_u32 as usize;
                self.component_buf.push(curr as i32);
                if self.component_buf.len() > LOCAL_PROBE_CAP {
                    exceeded_cap = true;
                    break;
                }

                let z = curr / stride_z;
                let rem = curr - z * stride_z;
                let y = rem / width;
                let x = rem - y * width;

                // Gravity-biased downward check FIRST (push to front of deque).
                if y > 0 {
                    let down = curr - width;
                    if materials[down] != 0 {
                        let dg = self.visited_gen[down];
                        if dg == grounded_gen || y - 1 == 0 || (flags[down] & FLAG_ANCHOR) != 0 {
                            grounded = true;
                            break;
                        }
                        if dg != probe_gen {
                            self.visited_gen[down] = probe_gen;
                            self.queue.push_front(down as u32);
                        }
                    }
                }

                let dirs = [
                    (x > 0).then(|| (curr - 1, y)),
                    (x + 1 < width).then(|| (curr + 1, y)),
                    (z > 0).then(|| (curr - stride_z, y)),
                    (z + 1 < depth).then(|| (curr + stride_z, y)),
                    (y + 1 < height).then(|| (curr + width, y + 1)),
                ];
                for (next_idx, ny) in dirs.into_iter().flatten() {
                    if materials[next_idx] != 0 {
                        let ng = self.visited_gen[next_idx];
                        if ng == grounded_gen || ny == 0 || (flags[next_idx] & FLAG_ANCHOR) != 0 {
                            grounded = true;
                            break;
                        }
                        if ng != probe_gen {
                            self.visited_gen[next_idx] = probe_gen;
                            self.queue.push_back(next_idx as u32);
                        }
                    }
                }
                if grounded {
                    break;
                }
            }

            if exceeded_cap {
                return true;
            }

            if grounded {
                for &ci in &self.component_buf {
                    self.visited_gen[ci as usize] = grounded_gen;
                }
            } else if !self.component_buf.is_empty() {
                for &ci in &self.component_buf {
                    self.visited_gen[ci as usize] = global_seen_gen;
                }
                islands.push(self.component_buf.clone());
            }
        }
        false
    }

    fn run_global_bitset_bfs(
        &mut self,
        width: usize,
        height: usize,
        depth: usize,
        materials: &[u8],
        flags: &[u8],
    ) -> Vec<Vec<i32>> {
        let stride_z = width * height;
        let total = stride_z * depth;
        self.supported_bits.fill(0);
        self.linear_queue.clear();

        // Seed all anchored cells (y == 0 or FLAG_ANCHOR).
        for z in 0..depth {
            let z_off = z * stride_z;
            for x in 0..width {
                let i = z_off + x;
                if materials[i] != 0 {
                    self.set_bit(i);
                    self.linear_queue.push(i as u32);
                }
            }
            for y in 1..height {
                let row_off = z_off + y * width;
                for x in 0..width {
                    let i = row_off + x;
                    if materials[i] != 0 && (flags[i] & FLAG_ANCHOR) != 0 && !self.get_bit(i) {
                        self.set_bit(i);
                        self.linear_queue.push(i as u32);
                    }
                }
            }
        }

        let mut head = 0usize;
        while head < self.linear_queue.len() {
            let curr = self.linear_queue[head] as usize;
            head += 1;

            let z = curr / stride_z;
            let rem = curr - z * stride_z;
            let y = rem / width;
            let x = rem - y * width;

            let neighbors = [
                (x > 0).then(|| curr - 1),
                (x + 1 < width).then(|| curr + 1),
                (y > 0).then(|| curr - width),
                (y + 1 < height).then(|| curr + width),
                (z > 0).then(|| curr - stride_z),
                (z + 1 < depth).then(|| curr + stride_z),
            ];
            for n in neighbors.into_iter().flatten() {
                if materials[n] != 0 && !self.get_bit(n) {
                    self.set_bit(n);
                    self.linear_queue.push(n as u32);
                }
            }
        }

        // Partition all unsupported solid cells into connected islands.
        let island_gen = self.next_gen();
        let mut islands: Vec<Vec<i32>> = Vec::new();
        for i in 0..total {
            if materials[i] == 0 || self.get_bit(i) || self.visited_gen[i] == island_gen {
                continue;
            }
            let mut comp: Vec<i32> = Vec::new();
            self.linear_queue.clear();
            self.linear_queue.push(i as u32);
            self.visited_gen[i] = island_gen;
            let mut q_head = 0usize;

            while q_head < self.linear_queue.len() {
                let curr = self.linear_queue[q_head] as usize;
                q_head += 1;
                comp.push(curr as i32);

                let z = curr / stride_z;
                let rem = curr - z * stride_z;
                let y = rem / width;
                let x = rem - y * width;

                let neighbors = [
                    (x > 0).then(|| curr - 1),
                    (x + 1 < width).then(|| curr + 1),
                    (y > 0).then(|| curr - width),
                    (y + 1 < height).then(|| curr + width),
                    (z > 0).then(|| curr - stride_z),
                    (z + 1 < depth).then(|| curr + stride_z),
                ];
                for n in neighbors.into_iter().flatten() {
                    if materials[n] != 0 && !self.get_bit(n) && self.visited_gen[n] != island_gen {
                        self.visited_gen[n] = island_gen;
                        self.linear_queue.push(n as u32);
                    }
                }
            }
            islands.push(comp);
        }

        islands
    }

    /// Runs scoped Foundation Shear and One-Sided Roof Cave-In on the damaged region touched by
    /// `seeds`, appending any newly detached cohesive masonry sections to `islands`.
    fn run_structural_shear_and_cavein(
        &mut self,
        dims: [usize; 3],
        materials: &[u8],
        flags: &[u8],
        seeds: &[i32],
        detached_gen: u32,
        islands: &mut Vec<Vec<i32>>,
    ) {
        let Some(sub) = self.compute_damaged_subbox(dims, materials, flags, seeds, detached_gen)
        else {
            return;
        };

        let [width, height, depth] = dims;
        let total = width * height * depth;
        self.ensure_xray_capacity_unfilled(total);
        self.clear_severed();

        let local_visit_gen = self.next_gen();
        self.build_local_support_and_load(dims, sub, materials, flags, detached_gen, local_visit_gen);
        if self.linear_queue.is_empty() {
            return;
        }
        self.local_solid_buf.clear();
        self.local_solid_buf.extend_from_slice(&self.linear_queue);

        self.detect_foundation_shear(dims, sub, materials, flags, detached_gen, local_visit_gen);
        self.detect_roof_cavein(dims, sub, materials, flags, detached_gen, local_visit_gen);

        if !self.severed_list.is_empty() {
            self.extract_post_fracture_islands(
                dims,
                sub,
                materials,
                flags,
                detached_gen,
                islands,
            );
            self.clear_severed();
        }
    }

    /// Collects non-terrain, non-anchor surviving structural seeds and returns the expanded XZ sub-box.
    fn compute_damaged_subbox(
        &mut self,
        dims: [usize; 3],
        materials: &[u8],
        flags: &[u8],
        seeds: &[i32],
        detached_gen: u32,
    ) -> Option<LocalSubBox> {
        let [width, height, depth] = dims;
        let stride_z = width * height;
        let total = stride_z * depth;
        self.seed_coords.clear();

        let mut min_x = width;
        let mut max_x = 0usize;
        let mut min_z = depth;
        let mut max_z = 0usize;

        for &raw_seed in seeds {
            if raw_seed < 0 || raw_seed as usize >= total {
                continue;
            }
            let i = raw_seed as usize;
            if materials[i] == 0
                || self.visited_gen[i] == detached_gen
                || (flags[i] & (FLAG_ANCHOR | FLAG_TERRAIN)) != 0
            {
                continue;
            }
            let z = i / stride_z;
            let rem = i - z * stride_z;
            let y = rem / width;
            if y == 0 {
                continue;
            }
            let x = rem - y * width;
            min_x = min_x.min(x);
            max_x = max_x.max(x);
            min_z = min_z.min(z);
            max_z = max_z.max(z);
            // Keep up to 128 spatially distributed seed coords for fast O(1) proximity checks.
            if self.seed_coords.len() < 128 {
                self.seed_coords.push((x as i32, y as i32, z as i32));
            }
        }

        if self.seed_coords.len() < SHEAR_MIN_STRUCTURAL_SEEDS {
            return None;
        }

        Some(LocalSubBox {
            x0: min_x.saturating_sub(SHEAR_REGION_PAD_XZ),
            x1: (max_x + SHEAR_REGION_PAD_XZ).min(width - 1),
            z0: min_z.saturating_sub(SHEAR_REGION_PAD_XZ),
            z1: (max_z + SHEAR_REGION_PAD_XZ).min(depth - 1),
        })
    }

    #[inline]
    fn ensure_xray_capacity_unfilled(&mut self, total: usize) {
        if self.xray_dist.len() != total {
            self.xray_dist.resize(total, u16::MAX);
        }
        if self.xray_load.len() != total {
            self.xray_load.resize(total, 0.0);
        }
    }

    #[inline]
    fn is_subbox_boundary_anchored(
        dims: [usize; 3],
        sub: LocalSubBox,
        materials: &[u8],
        x: usize,
        z: usize,
        i: usize,
    ) -> bool {
        let [width, height, depth] = dims;
        let stride_z = width * height;
        (x == sub.x0 && sub.x0 > 0 && materials[i - 1] != 0)
            || (x == sub.x1 && sub.x1 + 1 < width && materials[i + 1] != 0)
            || (z == sub.z0 && sub.z0 > 0 && materials[i - stride_z] != 0)
            || (z == sub.z1 && sub.z1 + 1 < depth && materials[i + stride_z] != 0)
    }

    /// Runs local support-distance BFS and reverse gravity-weighted load accumulation inside `sub`.
    fn build_local_support_and_load(
        &mut self,
        dims: [usize; 3],
        sub: LocalSubBox,
        materials: &[u8],
        flags: &[u8],
        detached_gen: u32,
        local_visit_gen: u32,
    ) {
        let [width, height, _depth] = dims;
        let stride_z = width * height;
        self.linear_queue.clear();

        // Seed y == 0, FLAG_ANCHOR, FLAG_TERRAIN ground bed, and continuing outer sub-box walls.
        for z in sub.z0..=sub.z1 {
            let z_off = z * stride_z;
            for y in 0..height {
                let row_off = z_off + y * width;
                for x in sub.x0..=sub.x1 {
                    let i = row_off + x;
                    if materials[i] == 0 || self.visited_gen[i] == detached_gen {
                        continue;
                    }
                    let is_anchor = y == 0
                        || (flags[i] & (FLAG_ANCHOR | FLAG_TERRAIN)) != 0
                        || Self::is_subbox_boundary_anchored(dims, sub, materials, x, z, i);
                    if is_anchor {
                        self.visited_gen[i] = local_visit_gen;
                        self.xray_dist[i] = 0;
                        self.xray_load[i] = 0.0;
                        self.linear_queue.push(i as u32);
                    }
                }
            }
        }

        let mut head = 0usize;
        while head < self.linear_queue.len() {
            let curr = self.linear_queue[head] as usize;
            head += 1;
            let next_d = self.xray_dist[curr].saturating_add(1);

            let z = curr / stride_z;
            let rem = curr - z * stride_z;
            let y = rem / width;
            let x = rem - y * width;

            let neighbors = [
                (x > sub.x0).then(|| curr - 1),
                (x < sub.x1).then(|| curr + 1),
                (y > 0).then(|| curr - width),
                (y + 1 < height).then(|| curr + width),
                (z > sub.z0).then(|| curr - stride_z),
                (z < sub.z1).then(|| curr + stride_z),
            ];
            for n in neighbors.into_iter().flatten() {
                if materials[n] != 0
                    && self.visited_gen[n] != detached_gen
                    && self.visited_gen[n] != local_visit_gen
                {
                    self.visited_gen[n] = local_visit_gen;
                    self.xray_dist[n] = next_d;
                    self.xray_load[n] = 0.0;
                    self.linear_queue.push(n as u32);
                }
            }
        }

        // Reverse-topological gravity-biased load flow (roof -> pillars -> ground).
        for &curr_u32 in self.linear_queue.iter().rev() {
            let curr = curr_u32 as usize;
            let d_curr = self.xray_dist[curr];
            if d_curr == 0 {
                continue;
            }
            let z = curr / stride_z;
            let rem = curr - z * stride_z;
            let y = rem / width;
            let x = rem - y * width;

            let mut sup_idx = [0usize; 6];
            let mut sup_w = [0.0f32; 6];
            let mut sup_cnt = 0usize;
            let mut sum_w = 0.0f32;

            let mut consider = |n: usize, w_val: f32| {
                if materials[n] != 0
                    && self.visited_gen[n] == local_visit_gen
                    && self.xray_dist[n] < d_curr
                {
                    sup_idx[sup_cnt] = n;
                    sup_w[sup_cnt] = w_val;
                    sum_w += w_val;
                    sup_cnt += 1;
                }
            };
            if y > 0 {
                consider(curr - width, 4.0);
            }
            if x > sub.x0 {
                consider(curr - 1, 1.0);
            }
            if x < sub.x1 {
                consider(curr + 1, 1.0);
            }
            if z > sub.z0 {
                consider(curr - stride_z, 1.0);
            }
            if z < sub.z1 {
                consider(curr + stride_z, 1.0);
            }
            if y + 1 < height {
                consider(curr + width, 0.5);
            }

            if sup_cnt > 0 && sum_w > 0.0 {
                let flow = (self.xray_load[curr] + 1.0) / sum_w;
                for k in 0..sup_cnt {
                    self.xray_load[sup_idx[k]] += flow * sup_w[k];
                }
            }
        }
    }

    #[inline]
    fn has_enough_nearby_seeds(
        &self,
        x: i32,
        y: i32,
        z: i32,
        max_xz: i32,
        max_y: i32,
        min_count: usize,
    ) -> bool {
        let mut count = 0usize;
        for &(sx, sy, sz) in &self.seed_coords {
            if (x - sx).abs() <= max_xz && (z - sz).abs() <= max_xz && (y - sy).abs() <= max_y {
                count += 1;
                if count >= min_count {
                    return true;
                }
            }
        }
        false
    }

    /// Detects overloaded base choke points adjacent to blast-undercut structure and marks them
    /// in `severed_bits`.
    fn detect_foundation_shear(
        &mut self,
        dims: [usize; 3],
        sub: LocalSubBox,
        materials: &[u8],
        flags: &[u8],
        detached_gen: u32,
        local_visit_gen: u32,
    ) {
        let [width, height, _depth] = dims;
        let stride_z = width * height;
        let max_y = SHEAR_BASE_MAX_Y.min(height.saturating_sub(1));

        for idx_k in 0..self.local_solid_buf.len() {
            let i = self.local_solid_buf[idx_k] as usize;
            if self.xray_dist[i] == 0 || (flags[i] & (FLAG_ANCHOR | FLAG_TERRAIN)) != 0 {
                continue;
            }
            let load = self.xray_load[i];
            if load <= SHEAR_LOAD_CAPACITY {
                continue;
            }
            let z = i / stride_z;
            let rem = i - z * stride_z;
            let y = rem / width;
            if y == 0 || y > max_y {
                continue;
            }
            let x = rem - y * width;

            if !self.has_enough_nearby_seeds(
                x as i32,
                y as i32,
                z as i32,
                SHEAR_SEED_RADIUS_XZ,
                SHEAR_SEED_RADIUS_Y,
                SHEAR_MIN_NEARBY_SEEDS,
            ) {
                continue;
            }

            let z_off = z * stride_z;
            // Pure vertical self-column height above `i`: tall intact walls have ~0 lateral load.
            let mut self_col_above = 0usize;
            let mut ny = y + 1;
            while ny < height {
                let up = z_off + ny * width + x;
                if materials[up] == 0 || self.visited_gen[up] == detached_gen {
                    break;
                }
                self_col_above += 1;
                ny += 1;
            }
            if load - (self_col_above as f32) < SHEAR_LATERAL_MIN {
                continue;
            }

            // Measure remaining horizontal support thickness in a 3x3 footprint at slice `y`.
            let mut local_sup_3x3 = 0u8;
            for dz in -1i32..=1 {
                let nz = z as i32 + dz;
                if nz < sub.z0 as i32 || nz > sub.z1 as i32 {
                    continue;
                }
                let nz_off = nz as usize * stride_z + y * width;
                for dx in -1i32..=1 {
                    let nx = x as i32 + dx;
                    if nx < sub.x0 as i32 || nx > sub.x1 as i32 {
                        continue;
                    }
                    let ni = nz_off + nx as usize;
                    if materials[ni] != 0 && self.visited_gen[ni] == local_visit_gen {
                        local_sup_3x3 += 1;
                    }
                }
            }
            if local_sup_3x3 > SHEAR_MAX_LOCAL_SUPPORT_3X3 && load <= SHEAR_EXTREME_CAPACITY {
                continue;
            }

            // Require genuine undercut overhead structure nearby (a crater/gap beneath upper
            // building cells) so intact un-damaged pillars never falsely shear.
            let undercut_nearby = self.count_nearby_undercut_cells(
                dims,
                sub,
                materials,
                flags,
                x,
                y,
                z,
                local_visit_gen,
            );
            if undercut_nearby < SHEAR_MIN_UNDERCUT_NEARBY {
                continue;
            }

            self.set_severed(i);
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn count_nearby_undercut_cells(
        &self,
        dims: [usize; 3],
        sub: LocalSubBox,
        materials: &[u8],
        flags: &[u8],
        cx: usize,
        cy: usize,
        cz: usize,
        local_visit_gen: u32,
    ) -> usize {
        let [width, height, _depth] = dims;
        let stride_z = width * height;
        let x0 = cx.saturating_sub(4).max(sub.x0);
        let x1 = (cx + 4).min(sub.x1);
        let z0 = cz.saturating_sub(4).max(sub.z0);
        let z1 = (cz + 4).min(sub.z1);
        let y_hi = (cy + 4).min(height - 1);

        let mut undercut = 0usize;
        for z in z0..=z1 {
            let z_off = z * stride_z;
            for x in x0..=x1 {
                // Only count columns that lack solid support at `cy` (the blasted floor slice).
                if materials[z_off + cy * width + x] != 0 {
                    continue;
                }
                for y in (cy + 1)..=y_hi {
                    let i = z_off + y * width + x;
                    if materials[i] != 0
                        && self.visited_gen[i] == local_visit_gen
                        && (flags[i] & (FLAG_ANCHOR | FLAG_TERRAIN)) == 0
                    {
                        undercut += 1;
                        if undercut >= SHEAR_MIN_UNDERCUT_NEARBY {
                            return undercut;
                        }
                        break;
                    }
                }
            }
        }
        undercut
    }

    /// Detects unbraced one-sided cantilevered roof/upper-floor slabs (`y >= 5`, air directly below,
    /// horizontal distance `>= 5` from continuous vertical support, lacking two-sided arch bracing)
    /// and marks cohesive slabs (`>= 16` voxels) in `severed_bits`.
    fn detect_roof_cavein(
        &mut self,
        dims: [usize; 3],
        sub: LocalSubBox,
        materials: &[u8],
        flags: &[u8],
        detached_gen: u32,
        local_visit_gen: u32,
    ) {
        let [width, height, _depth] = dims;
        if height <= ROOF_CAVEIN_MIN_Y {
            return;
        }
        let stride_z = width * height;
        let lw = sub.lw();
        let ld = sub.ld();
        let col_count = lw * ld;

        self.col_support.clear();
        self.col_support.resize(col_count, 0);
        self.col_hdist.clear();
        self.col_hdist.resize(col_count, u8::MAX);
        self.col_queue.clear();

        // 1. Mark columns with continuous non-severed vertical support from ground up to y >= 4
        //    (or continuing structure along sub-box perimeter).
        for lz in 0..ld {
            let z = sub.z0 + lz;
            let z_off = z * stride_z;
            for lx in 0..lw {
                let x = sub.x0 + lx;
                let mut continuous_h = 0usize;
                for y in 0..height {
                    let i = z_off + y * width + x;
                    if materials[i] == 0
                        || self.visited_gen[i] == detached_gen
                        || self.is_severed(i)
                    {
                        break;
                    }
                    continuous_h = y + 1;
                    if continuous_h >= ROOF_CAVEIN_MIN_Y {
                        break;
                    }
                }
                let boundary_cont = (lx == 0 && sub.x0 > 0)
                    || (lx + 1 == lw && sub.x1 + 1 < width)
                    || (lz == 0 && sub.z0 > 0)
                    || (lz + 1 == ld && sub.z1 + 1 < dims[2]);
                let has_boundary_wall = boundary_cont && {
                    let mut found = false;
                    for y in ROOF_CAVEIN_MIN_Y..height {
                        let i = z_off + y * width + x;
                        if materials[i] != 0
                            && Self::is_subbox_boundary_anchored(dims, sub, materials, x, z, i)
                        {
                            found = true;
                            break;
                        }
                    }
                    found
                };

                if continuous_h >= ROOF_CAVEIN_MIN_Y || has_boundary_wall {
                    let ci = lx + lw * lz;
                    self.col_support[ci] = 1;
                    self.col_hdist[ci] = 0;
                    self.col_queue.push(ci as u32);
                }
            }
        }

        // 2. 2D Manhattan distance BFS from continuous vertical support columns.
        let mut qh = 0usize;
        while qh < self.col_queue.len() {
            let ci = self.col_queue[qh] as usize;
            qh += 1;
            let next_d = self.col_hdist[ci].saturating_add(1);
            let lz = ci / lw;
            let lx = ci - lz * lw;
            let c_neighbors = [
                (lx > 0).then(|| ci - 1),
                (lx + 1 < lw).then(|| ci + 1),
                (lz > 0).then(|| ci - lw),
                (lz + 1 < ld).then(|| ci + lw),
            ];
            for n in c_neighbors.into_iter().flatten() {
                if self.col_hdist[n] == u8::MAX {
                    self.col_hdist[n] = next_d;
                    self.col_queue.push(n as u32);
                }
            }
        }

        // 3. Collect unbraced one-sided cantilevered roof/upper-floor cells near damaged seeds.
        let mut cand_cells: Vec<usize> = Vec::new();
        for lz in 0..ld {
            let z = sub.z0 + lz;
            let z_off = z * stride_z;
            for lx in 0..lw {
                let hdist = self.col_hdist[lx + lw * lz];
                if hdist < ROOF_CAVEIN_MIN_HDIST {
                    continue;
                }
                let x = sub.x0 + lx;
                if !self.has_enough_nearby_seeds(
                    x as i32,
                    ROOF_CAVEIN_MIN_Y as i32,
                    z as i32,
                    ROOF_CAVEIN_SEED_RADIUS_XZ,
                    height as i32,
                    SHEAR_MIN_NEARBY_SEEDS,
                ) {
                    continue;
                }
                for y in ROOF_CAVEIN_MIN_Y..height {
                    let i = z_off + y * width + x;
                    if materials[i] == 0
                        || self.visited_gen[i] != local_visit_gen
                        || self.is_severed(i)
                        || (flags[i] & (FLAG_ANCHOR | FLAG_TERRAIN)) != 0
                    {
                        continue;
                    }
                    // Must have air directly below (unsupported roof/floor underside).
                    if materials[i - width] != 0 {
                        continue;
                    }
                    if !self.has_enough_nearby_seeds(
                        x as i32,
                        y as i32,
                        z as i32,
                        ROOF_CAVEIN_SEED_RADIUS_XZ,
                        ROOF_CAVEIN_SEED_RADIUS_Y,
                        SHEAR_MIN_NEARBY_SEEDS,
                    ) {
                        continue;
                    }
                    // Protect two-sided arches/bridges/intact roof spans!
                    if self.has_two_sided_bracing(dims, sub, materials, x, y, z) {
                        continue;
                    }
                    // Mark this underside roof cell + contiguous upper roof layers in same column.
                    let mut uy = y;
                    while uy < height {
                        let ui = z_off + uy * width + x;
                        if materials[ui] == 0
                            || self.visited_gen[ui] != local_visit_gen
                            || (flags[ui] & (FLAG_ANCHOR | FLAG_TERRAIN)) != 0
                        {
                            break;
                        }
                        cand_cells.push(ui);
                        uy += 1;
                    }
                }
            }
        }

        if cand_cells.len() < ROOF_CAVEIN_MIN_SLAB_CELLS {
            return;
        }

        // Only fracture cohesive cantilevered roof slabs >= ROOF_CAVEIN_MIN_SLAB_CELLS.
        let cand_gen = self.next_gen();
        for &ci in &cand_cells {
            self.visited_gen[ci] = cand_gen;
        }
        let grouped_gen = self.next_gen();
        for &start in &cand_cells {
            if self.visited_gen[start] != cand_gen {
                continue;
            }
            self.component_buf.clear();
            self.linear_queue.clear();
            self.linear_queue.push(start as u32);
            self.visited_gen[start] = grouped_gen;
            let mut h = 0usize;
            while h < self.linear_queue.len() {
                let curr = self.linear_queue[h] as usize;
                h += 1;
                self.component_buf.push(curr as i32);
                let z = curr / stride_z;
                let rem = curr - z * stride_z;
                let y = rem / width;
                let x = rem - y * width;
                let neighbors = [
                    (x > sub.x0).then(|| curr - 1),
                    (x < sub.x1).then(|| curr + 1),
                    (y > 0).then(|| curr - width),
                    (y + 1 < height).then(|| curr + width),
                    (z > sub.z0).then(|| curr - stride_z),
                    (z < sub.z1).then(|| curr + stride_z),
                ];
                for n in neighbors.into_iter().flatten() {
                    if self.visited_gen[n] == cand_gen {
                        self.visited_gen[n] = grouped_gen;
                        self.linear_queue.push(n as u32);
                    }
                }
            }
            if self.component_buf.len() >= ROOF_CAVEIN_MIN_SLAB_CELLS {
                for k in 0..self.component_buf.len() {
                    let idx = self.component_buf[k] as usize;
                    self.set_severed(idx);
                }
            }
        }
    }

    /// Returns `true` if a roof/bridge cell at `(x, y, z)` has continuous solid bracing reaching
    /// grounded vertical support columns on BOTH sides along X or BOTH sides along Z.
    fn has_two_sided_bracing(
        &self,
        dims: [usize; 3],
        sub: LocalSubBox,
        materials: &[u8],
        x: usize,
        y: usize,
        z: usize,
    ) -> bool {
        let [width, height, _depth] = dims;
        let stride_z = width * height;
        let lw = sub.lw();

        let scan_dir = |dx: isize, dz: isize| -> bool {
            let mut cx = x as isize;
            let mut cz = z as isize;
            for _ in 0..ROOF_CAVEIN_BRACE_SCAN {
                cx += dx;
                cz += dz;
                if cx < sub.x0 as isize
                    || cx > sub.x1 as isize
                    || cz < sub.z0 as isize
                    || cz > sub.z1 as isize
                {
                    return false;
                }
                let ux = cx as usize;
                let uz = cz as usize;
                let col_off = uz * stride_z + ux;
                // Bridge/arch spans may curve vertically by +-1 voxel per step.
                let solid_here = materials[col_off + y * width] != 0
                    || (y > 0 && materials[col_off + (y - 1) * width] != 0)
                    || (y + 1 < height && materials[col_off + (y + 1) * width] != 0);
                if !solid_here {
                    return false;
                }
                let lx = ux - sub.x0;
                let lz = uz - sub.z0;
                if self.col_support[lx + lw * lz] != 0 {
                    return true;
                }
            }
            false
        };

        (scan_dir(-1, 0) && scan_dir(1, 0)) || (scan_dir(0, -1) && scan_dir(0, 1))
    }

    /// Re-runs local connectivity inside `sub` treating `severed_bits` as fractured, extracting
    /// cohesive detached slabs/walls (`>= MIN_SHEAR_ISLAND_CELLS`).
    fn extract_post_fracture_islands(
        &mut self,
        dims: [usize; 3],
        sub: LocalSubBox,
        materials: &[u8],
        flags: &[u8],
        detached_gen: u32,
        islands: &mut Vec<Vec<i32>>,
    ) {
        let [width, height, _depth] = dims;
        let stride_z = width * height;
        let still_supported_gen = self.next_gen();
        self.linear_queue.clear();

        // Seed all non-severed ground/anchor/terrain/outer-boundary cells in `local_solid_buf`.
        for idx_k in 0..self.local_solid_buf.len() {
            let i = self.local_solid_buf[idx_k] as usize;
            if self.xray_dist[i] != 0 || self.is_severed(i) {
                continue;
            }
            self.visited_gen[i] = still_supported_gen;
            self.linear_queue.push(i as u32);
        }

        let mut head = 0usize;
        while head < self.linear_queue.len() {
            let curr = self.linear_queue[head] as usize;
            head += 1;
            let z = curr / stride_z;
            let rem = curr - z * stride_z;
            let y = rem / width;
            let x = rem - y * width;
            let neighbors = [
                (x > sub.x0).then(|| curr - 1),
                (x < sub.x1).then(|| curr + 1),
                (y > 0).then(|| curr - width),
                (y + 1 < height).then(|| curr + width),
                (z > sub.z0).then(|| curr - stride_z),
                (z < sub.z1).then(|| curr + stride_z),
            ];
            for n in neighbors.into_iter().flatten() {
                if materials[n] != 0
                    && !self.is_severed(n)
                    && self.visited_gen[n] != detached_gen
                    && self.visited_gen[n] != still_supported_gen
                {
                    self.visited_gen[n] = still_supported_gen;
                    self.linear_queue.push(n as u32);
                }
            }
        }

        // Partition newly unsupported cells (including severed seam cells attached to them).
        let shear_island_gen = self.next_gen();
        for idx_k in 0..self.local_solid_buf.len() {
            let start = self.local_solid_buf[idx_k] as usize;
            if self.xray_dist[start] == 0
                || (flags[start] & (FLAG_ANCHOR | FLAG_TERRAIN)) != 0
                || self.visited_gen[start] == detached_gen
                || self.visited_gen[start] == still_supported_gen
                || self.visited_gen[start] == shear_island_gen
            {
                continue;
            }
            let mut comp: Vec<i32> = Vec::new();
            self.linear_queue.clear();
            self.linear_queue.push(start as u32);
            self.visited_gen[start] = shear_island_gen;
            let mut q_head = 0usize;
            while q_head < self.linear_queue.len() {
                let curr = self.linear_queue[q_head] as usize;
                q_head += 1;
                comp.push(curr as i32);
                let cz = curr / stride_z;
                let crem = curr - cz * stride_z;
                let cy = crem / width;
                let cx = crem - cy * width;
                let neighbors = [
                    (cx > sub.x0).then(|| curr - 1),
                    (cx < sub.x1).then(|| curr + 1),
                    (cy > 1).then(|| curr - width),
                    (cy + 1 < height).then(|| curr + width),
                    (cz > sub.z0).then(|| curr - stride_z),
                    (cz < sub.z1).then(|| curr + stride_z),
                ];
                for n in neighbors.into_iter().flatten() {
                    if materials[n] != 0
                        && (flags[n] & (FLAG_ANCHOR | FLAG_TERRAIN)) == 0
                        && self.visited_gen[n] != detached_gen
                        && self.visited_gen[n] != still_supported_gen
                        && self.visited_gen[n] != shear_island_gen
                    {
                        self.visited_gen[n] = shear_island_gen;
                        self.linear_queue.push(n as u32);
                    }
                }
            }
            if comp.len() >= MIN_SHEAR_ISLAND_CELLS {
                islands.push(comp);
            }
        }
    }

    /// Computes a read-only structural load & keystone leverage map without mutating the grid.
    ///
    /// Runs a ground-up support-distance BFS followed by reverse-topological gravity-weighted
    /// load accumulation to identify high-stress pillars/arches and low-redundancy keystone
    /// hotspots whose removal collapses the largest elevated mass.
    #[must_use]
    pub fn compute_structural_xray(
        &mut self,
        dims: [usize; 3],
        materials: &[u8],
        flags: &[u8],
        max_hotspots: usize,
    ) -> StructuralXrayResult {
        let mut out = StructuralXrayResult::default();
        let [width, height, depth] = dims;
        if width == 0 || height == 0 || depth == 0 {
            return out;
        }
        let stride_z = width * height;
        let total = stride_z * depth;
        if materials.len() < total || flags.len() < total {
            return out;
        }

        self.ensure_xray_capacity(total);
        self.build_support_distance_dag(width, height, depth, materials, flags);
        if self.linear_queue.is_empty() {
            return out;
        }
        self.accumulate_reverse_load(width, height, depth, materials);

        let mut candidates: Vec<(usize, f32, f32)> = Vec::new();
        let mut max_load = 0.0f32;
        for &idx_u32 in &self.linear_queue {
            let i = idx_u32 as usize;
            if self.xray_dist[i] == 0 {
                continue;
            }
            if (flags[i] & (FLAG_ANCHOR | FLAG_TERRAIN)) != 0 {
                continue;
            }
            let load = self.xray_load[i];
            if load < MIN_PILLAR_LOAD {
                continue;
            }
            let z = i / stride_z;
            let rem = i - z * stride_z;
            let y = rem / width;
            if y == 0 {
                continue;
            }
            let x = rem - y * width;

            let mut horiz_neighbors = 0u8;
            if x > 0 && self.xray_dist[i - 1] != u16::MAX {
                horiz_neighbors += 1;
            }
            if x + 1 < width && self.xray_dist[i + 1] != u16::MAX {
                horiz_neighbors += 1;
            }
            if z > 0 && self.xray_dist[i - stride_z] != u16::MAX {
                horiz_neighbors += 1;
            }
            if z + 1 < depth && self.xray_dist[i + stride_z] != u16::MAX {
                horiz_neighbors += 1;
            }

            let redundancy_mult = match horiz_neighbors {
                0 => 2.0,
                1 => 1.7,
                2 => 1.4,
                3 => 1.1,
                _ => 0.75,
            };
            let base_bonus = if y <= 10 { 1.15 } else { 1.0 };
            let leverage = load * redundancy_mult * base_bonus;
            if load > max_load {
                max_load = load;
            }
            candidates.push((i, load, leverage));
        }

        if candidates.is_empty() || max_load <= 0.0 {
            return out;
        }

        // Top load-bearing pillar cells (capped to keep MultiMesh upload fast on Tier 3).
        if candidates.len() > MAX_PILLAR_CELLS {
            candidates.select_nth_unstable_by(MAX_PILLAR_CELLS, |a, b| b.1.total_cmp(&a.1));
            candidates.truncate(MAX_PILLAR_CELLS);
        }
        candidates.sort_unstable_by(|a, b| b.1.total_cmp(&a.1));

        let inv_max = 1.0 / max_load;
        out.pillar_cells.reserve(candidates.len());
        out.pillar_stress.reserve(candidates.len());
        for &(cell_idx, load, _) in &candidates {
            out.pillar_cells.push(cell_idx as i32);
            let stress = (load * inv_max).powf(0.65).clamp(0.0, 1.0);
            out.pillar_stress.push(stress);
        }

        // Top spatially separated keystone leverage hotspots.
        let hs_cap = max_hotspots.min(64);
        if hs_cap > 0 {
            candidates.sort_unstable_by(|a, b| b.2.total_cmp(&a.2));
            let mut chosen_coords: Vec<(i32, i32, i32)> = Vec::with_capacity(hs_cap);
            for &(cell_idx, load, _) in &candidates {
                if out.hotspot_cells.len() >= hs_cap {
                    break;
                }
                let z = (cell_idx / stride_z) as i32;
                let rem = cell_idx - (z as usize) * stride_z;
                let y = (rem / width) as i32;
                let x = (rem - (y as usize) * width) as i32;

                let too_close = chosen_coords.iter().any(|&(ox, oy, oz)| {
                    let dx = x - ox;
                    let dy = y - oy;
                    let dz = z - oz;
                    dx * dx + dy * dy + dz * dz < HOTSPOT_MIN_DIST_SQ
                });
                if too_close {
                    continue;
                }
                chosen_coords.push((x, y, z));
                out.hotspot_cells.push(cell_idx as i32);
                out.hotspot_mass.push(load.round().max(1.0) as i32);
            }
        }

        out
    }

    fn ensure_xray_capacity(&mut self, total: usize) {
        if self.xray_dist.len() != total {
            self.xray_dist.resize(total, u16::MAX);
        } else {
            self.xray_dist.fill(u16::MAX);
        }
        if self.xray_load.len() != total {
            self.xray_load.resize(total, 0.0);
        }
    }

    fn build_support_distance_dag(
        &mut self,
        width: usize,
        height: usize,
        depth: usize,
        materials: &[u8],
        flags: &[u8],
    ) {
        let stride_z = width * height;
        self.linear_queue.clear();

        for z in 0..depth {
            let z_off = z * stride_z;
            for x in 0..width {
                let i = z_off + x;
                if materials[i] != 0 {
                    self.xray_dist[i] = 0;
                    self.xray_load[i] = 0.0;
                    self.linear_queue.push(i as u32);
                }
            }
            for y in 1..height {
                let row_off = z_off + y * width;
                for x in 0..width {
                    let i = row_off + x;
                    if materials[i] != 0
                        && (flags[i] & FLAG_ANCHOR) != 0
                        && self.xray_dist[i] == u16::MAX
                    {
                        self.xray_dist[i] = 0;
                        self.xray_load[i] = 0.0;
                        self.linear_queue.push(i as u32);
                    }
                }
            }
        }

        let mut head = 0usize;
        while head < self.linear_queue.len() {
            let curr = self.linear_queue[head] as usize;
            head += 1;
            let next_d = self.xray_dist[curr].saturating_add(1);

            let z = curr / stride_z;
            let rem = curr - z * stride_z;
            let y = rem / width;
            let x = rem - y * width;

            let neighbors = [
                (x > 0).then(|| curr - 1),
                (x + 1 < width).then(|| curr + 1),
                (y > 0).then(|| curr - width),
                (y + 1 < height).then(|| curr + width),
                (z > 0).then(|| curr - stride_z),
                (z + 1 < depth).then(|| curr + stride_z),
            ];
            for n in neighbors.into_iter().flatten() {
                if materials[n] != 0 && self.xray_dist[n] == u16::MAX {
                    self.xray_dist[n] = next_d;
                    self.xray_load[n] = 0.0;
                    self.linear_queue.push(n as u32);
                }
            }
        }
    }

    fn accumulate_reverse_load(
        &mut self,
        width: usize,
        height: usize,
        depth: usize,
        materials: &[u8],
    ) {
        let stride_z = width * height;
        for &curr_u32 in self.linear_queue.iter().rev() {
            let curr = curr_u32 as usize;
            let d_curr = self.xray_dist[curr];
            if d_curr == 0 {
                continue;
            }
            let z = curr / stride_z;
            let rem = curr - z * stride_z;
            let y = rem / width;
            let x = rem - y * width;

            let mut sup_idx = [0usize; 6];
            let mut sup_w = [0.0f32; 6];
            let mut sup_cnt = 0usize;
            let mut sum_w = 0.0f32;

            let mut consider = |n: usize, w_val: f32| {
                if materials[n] != 0 && self.xray_dist[n] < d_curr {
                    sup_idx[sup_cnt] = n;
                    sup_w[sup_cnt] = w_val;
                    sum_w += w_val;
                    sup_cnt += 1;
                }
            };
            if y > 0 {
                consider(curr - width, 4.0);
            }
            if x > 0 {
                consider(curr - 1, 1.0);
            }
            if x + 1 < width {
                consider(curr + 1, 1.0);
            }
            if z > 0 {
                consider(curr - stride_z, 1.0);
            }
            if z + 1 < depth {
                consider(curr + stride_z, 1.0);
            }
            if y + 1 < height {
                consider(curr + width, 0.5);
            }

            if sup_cnt > 0 && sum_w > 0.0 {
                let flow = (self.xray_load[curr] + 1.0) / sum_w;
                for k in 0..sup_cnt {
                    self.xray_load[sup_idx[k]] += flow * sup_w[k];
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Instant;

    #[test]
    fn severing_arch_pillars_detaches_span_only() {
        let (w, h, d) = (16, 12, 8);
        let mut mats = vec![0u8; w * h * d];
        let flags = vec![0u8; w * h * d];

        for x in 0..w {
            mats[x + (w * h) * 4] = 1;
        }
        for y in 1..=5 {
            mats[2 + w * y + (w * h) * 4] = 2;
            mats[10 + w * y + (w * h) * 4] = 2;
        }
        for x in 2..=10 {
            mats[x + w * 6 + (w * h) * 4] = 3;
        }

        let mut ws = CollapseWorkspace::default();
        let seed = (6 + w * 6 + (w * h) * 4) as i32;
        assert!(ws
            .find_detached_islands([w, h, d], &mats, &flags, &[seed], 8)
            .is_empty());

        mats[2 + w * 2 + (w * h) * 4] = 0;
        assert!(ws
            .find_detached_islands([w, h, d], &mats, &flags, &[seed], 8)
            .is_empty());

        mats[10 + w * 2 + (w * h) * 4] = 0;
        let islands = ws.find_detached_islands([w, h, d], &mats, &flags, &[seed], 8);
        assert_eq!(islands.len(), 1);
        assert_eq!(islands[0].len(), 15);
    }

    #[test]
    fn column_removal_detaches_entire_upper_tower_section_in_one_drop() {
        let (w, h, d) = (64, 32, 80);
        let stride_z = w * h;
        let mut mats = vec![0u8; stride_z * d];
        let flags = vec![0u8; stride_z * d];
        let idx = |x: usize, y: usize, z: usize| x + w * y + stride_z * z;

        for z in 20..60 {
            for x in 10..54 {
                mats[idx(x, 0, z)] = 1;
            }
        }

        let piers = [(20usize, 30usize), (34, 30), (20, 44), (34, 44)];
        for &(px, pz) in &piers {
            for y in 1..=6 {
                for dz in 0..2 {
                    for dx in 0..2 {
                        mats[idx(px + dx, y, pz + dz)] = 2;
                    }
                }
            }
        }

        let mut upper_tower_voxels = 0usize;
        for z in 30..46 {
            for y in 7..=22 {
                for x in 20..36 {
                    mats[idx(x, y, z)] = 3;
                    upper_tower_voxels += 1;
                }
            }
        }

        for y in 1..=14 {
            mats[idx(50, y, 40)] = 2;
        }

        let mut ws = CollapseWorkspace::default();
        // Untouched tower with empty seeds: 0 false collapse!
        assert!(ws
            .find_detached_islands([w, h, d], &mats, &flags, &[], 16)
            .is_empty());

        // Cut all 4 piers: entire 4,096+ voxel upper tower detaches cleanly while control pillar stands!
        let mut seeds = Vec::new();
        for &(px, pz) in &piers {
            for y in 2..=4 {
                for dz in 0..2 {
                    for dx in 0..2 {
                        mats[idx(px + dx, y, pz + dz)] = 0;
                    }
                }
            }
            seeds.push(idx(px, 5, pz) as i32);
        }
        seeds.push(idx(50, 14, 40) as i32);

        let islands = ws.find_detached_islands([w, h, d], &mats, &flags, &seeds, 16);
        assert_eq!(islands.len(), 1, "entire upper tower should detach as 1 cohesive island");
        assert_eq!(islands[0].len(), upper_tower_voxels + 32);
        let control_top = idx(50, 14, 40) as i32;
        assert!(!islands[0].contains(&control_top));
    }

    #[test]
    fn intact_two_pier_arch_bridge_has_zero_false_collapse() {
        let (w, h, d) = (48, 24, 32);
        let stride_z = w * h;
        let mut mats = vec![0u8; stride_z * d];
        let flags = vec![0u8; stride_z * d];
        let idx = |x: usize, y: usize, z: usize| x + w * y + stride_z * z;

        // Ground bedrock
        for z in 4..28 {
            for x in 4..44 {
                mats[idx(x, 0, z)] = 1;
            }
        }

        // Two solid 3x4 bridge piers at x=10..13 and x=31..34, z=12..16, y=1..=8
        for z in 12..16 {
            for y in 1..=8 {
                for x in 10..13 {
                    mats[idx(x, y, z)] = 2;
                }
                for x in 31..34 {
                    mats[idx(x, y, z)] = 2;
                }
            }
        }
        // Wide 24-voxel two-pier bridge deck (x=10..34, y=9..=10, z=12..16; 192 voxels)
        for z in 12..16 {
            for y in 9..=10 {
                for x in 10..34 {
                    mats[idx(x, y, z)] = 3;
                }
            }
        }

        let mut ws = CollapseWorkspace::default();
        // Empty seeds -> zero collapse.
        assert!(ws
            .find_detached_islands([w, h, d], &mats, &flags, &[], 16)
            .is_empty());

        // Even with 12+ seeds placed directly along the center of the intact 18-voxel arch span,
        // two-sided arch bracing + balanced pier loads must yield strictly ZERO false collapse!
        let mut seeds = Vec::new();
        for x in 18..26 {
            seeds.push(idx(x, 9, 13) as i32);
            seeds.push(idx(x, 9, 14) as i32);
        }
        let islands = ws.find_detached_islands([w, h, d], &mats, &flags, &seeds, 16);
        assert!(
            islands.is_empty(),
            "intact two-pier arch bridge must have 0 false collapse (got {} islands, top={})",
            islands.len(),
            islands.first().map_or(0, Vec::len)
        );
    }

    #[test]
    fn compromised_foundation_shears_large_upper_building_section() {
        let (w, h, d) = (48, 28, 48);
        let stride_z = w * h;
        let mut mats = vec![0u8; stride_z * d];
        let flags = vec![0u8; stride_z * d];
        let idx = |x: usize, y: usize, z: usize| x + w * y + stride_z * z;

        // Bedrock ground at y = 0
        for z in 8..40 {
            for x in 8..40 {
                mats[idx(x, 0, z)] = 1;
            }
        }

        // Hollow masonry building (x=16..30, z=18..28, y=1..=14) with 2-thick roof (y=15..=16)
        // plus an untouched neighboring warehouse at x=36..40, z=18..24, y=1..=10.
        for z in 18..28 {
            for y in 1..=14 {
                for x in 16..30 {
                    let is_wall = x == 16 || x == 29 || z == 18 || z == 27;
                    if is_wall {
                        mats[idx(x, y, z)] = 2;
                    }
                }
            }
            for y in 15..=16 {
                for x in 16..30 {
                    mats[idx(x, y, z)] = 3;
                }
            }
        }
        // Separate intact warehouse that must remain untouched
        for z in 18..24 {
            for y in 1..=10 {
                for x in 36..40 {
                    mats[idx(x, y, z)] = 2;
                }
            }
        }

        // Blast out 90% of the building's base (y=1..=4), leaving ONLY a tiny 2-voxel sliver at
        // (16, 1..=4, 18) and (17, 1..=4, 18) holding the entire 800+ voxel upper building!
        let mut seeds = Vec::new();
        for z in 18..28 {
            for y in 1..=4 {
                for x in 16..30 {
                    let keep_sliver = z == 18 && (x == 16 || x == 17);
                    if !keep_sliver {
                        mats[idx(x, y, z)] = 0;
                    }
                }
            }
        }
        // Crater-rim seeds around the blasted base (surviving cells at y=5 and the sliver at x=17).
        for x in 16..30 {
            if mats[idx(x, 5, 18)] != 0 {
                seeds.push(idx(x, 5, 18) as i32);
            }
            if mats[idx(x, 5, 27)] != 0 {
                seeds.push(idx(x, 5, 27) as i32);
            }
        }
        seeds.push(idx(17, 3, 18) as i32);

        let mut ws = CollapseWorkspace::default();
        let islands = ws.find_detached_islands([w, h, d], &mats, &flags, &seeds, 16);
        assert!(
            !islands.is_empty(),
            "overloaded 2-voxel base sliver must shear and drop the compromised building"
        );
        let total_dropped: usize = islands.iter().map(Vec::len).sum();
        assert!(
            total_dropped >= 500,
            "compromised foundation shear must drop large upper building section (got {total_dropped} voxels)"
        );
        // Untouched neighboring warehouse must NOT be dropped.
        let warehouse_cell = idx(38, 8, 20) as i32;
        assert!(
            !islands.iter().any(|c| c.contains(&warehouse_cell)),
            "untouched neighboring warehouse must not collapse"
        );
    }

    #[test]
    fn roof_slab_caves_inward_when_supporting_walls_disappear() {
        let (w, h, d) = (48, 24, 40);
        let stride_z = w * h;
        let mut mats = vec![0u8; stride_z * d];
        let flags = vec![0u8; stride_z * d];
        let idx = |x: usize, y: usize, z: usize| x + w * y + stride_z * z;

        for z in 4..36 {
            for x in 4..44 {
                mats[idx(x, 0, z)] = 1;
            }
        }

        // Only a thick back wall at z=12 (x=14..30, y=1..=8) remains; front & side walls at z=24
        // were blasted away leaving a 12-voxel deep overhanging roof slab (z=12..24, x=14..30, y=9..=10).
        for y in 1..=8 {
            for x in 14..30 {
                mats[idx(x, y, 12)] = 2;
                mats[idx(x, y, 13)] = 2;
            }
        }
        for z in 12..24 {
            for y in 9..=10 {
                for x in 14..30 {
                    mats[idx(x, y, z)] = 3;
                }
            }
        }

        // Crater rim seeds along the freshly blasted front roof edge (z=23, y=9).
        let mut seeds = Vec::new();
        for x in 16..28 {
            seeds.push(idx(x, 9, 23) as i32);
        }

        let mut ws = CollapseWorkspace::default();
        let islands = ws.find_detached_islands([w, h, d], &mats, &flags, &seeds, 16);
        assert!(
            !islands.is_empty(),
            "one-sided unbraced roof slab must cave inward when front/side walls disappear"
        );
        assert!(
            islands[0].len() >= 100,
            "expected large cohesive roof slab cave-in (>= 100 voxels), got {}",
            islands[0].len()
        );
        // Back wall itself must remain standing.
        let back_wall_cell = idx(20, 4, 12) as i32;
        assert!(!islands.iter().any(|c| c.contains(&back_wall_cell)));
    }

    #[test]
    fn full_tier3_grid_structural_shear_runs_within_2_5ms_budget() {
        let (w, h, d) = (96, 64, 128);
        let stride_z = w * h;
        let total = stride_z * d;
        let mut mats = vec![0u8; total];
        let mut flags = vec![0u8; total];
        let idx = |x: usize, y: usize, z: usize| x + w * y + stride_z * z;

        for z in 16..112 {
            for x in 12..84 {
                let i = idx(x, 0, z);
                mats[i] = 1;
                flags[i] = FLAG_ANCHOR;
            }
        }
        // Build a large damaged Tier 3 fortress tower (x=36..56, z=48..68, y=1..=26)
        for z in 48..68 {
            for y in 1..=24 {
                for x in 36..56 {
                    let is_wall = x <= 37 || x >= 54 || z <= 49 || z >= 66;
                    if is_wall {
                        mats[idx(x, y, z)] = 2;
                    }
                }
            }
            for y in 25..=26 {
                for x in 36..56 {
                    mats[idx(x, y, z)] = 3;
                }
            }
        }
        // Blast out base on front/sides leaving a thin sliver at (36, 1..=5, 48..50)
        for z in 48..68 {
            for y in 1..=5 {
                for x in 36..56 {
                    let keep = x == 36 && z <= 49;
                    if !keep {
                        mats[idx(x, y, z)] = 0;
                    }
                }
            }
        }
        let mut seeds = Vec::new();
        for x in 36..56 {
            if mats[idx(x, 6, 67)] != 0 {
                seeds.push(idx(x, 6, 67) as i32);
            }
        }
        seeds.push(idx(36, 4, 49) as i32);

        let mut ws = CollapseWorkspace::default();
        // Warm workspace buffers once (steady-state tick).
        let warmup = ws.find_detached_islands([w, h, d], &mats, &flags, &seeds, 16);
        assert!(!warmup.is_empty());

        let t0 = Instant::now();
        let islands = ws.find_detached_islands([w, h, d], &mats, &flags, &seeds, 16);
        let elapsed_ms = t0.elapsed().as_secs_f64() * 1000.0;
        let dropped: usize = islands.iter().map(Vec::len).sum();
        assert!(dropped >= 800, "Tier 3 tower shear must drop >= 800 voxels (got {dropped})");
        // Debug builds are ~8-12x slower than --release; enforce strict < 2.5 ms in release and < 25 ms in debug.
        let budget_ms = if cfg!(debug_assertions) { 25.0 } else { 2.5 };
        assert!(
            elapsed_ms < budget_ms,
            "Tier 3 96x64x128 collapse took {elapsed_ms:.3} ms (budget < {budget_ms} ms)"
        );
    }

    #[test]
    fn structural_xray_highlights_load_bearing_pillars_and_excludes_free_roof_voxels() {
        let (w, h, d) = (32, 24, 32);
        let stride_z = w * h;
        let mut mats = vec![0u8; stride_z * d];
        let flags = vec![0u8; stride_z * d];
        let idx = |x: usize, y: usize, z: usize| x + w * y + stride_z * z;

        for z in 4..28 {
            for x in 4..28 {
                mats[idx(x, 0, z)] = 1;
            }
        }

        let pillars = [(11usize, 11usize), (20, 11), (11, 20), (20, 20)];
        for &(px, pz) in &pillars {
            for y in 1..=6 {
                mats[idx(px, y, pz)] = 2;
            }
        }
        for z in 11..=20 {
            for y in 7..=12 {
                for x in 11..=20 {
                    mats[idx(x, y, z)] = 3;
                }
            }
        }

        let mats_before = mats.clone();
        let mut ws = CollapseWorkspace::default();
        let xray = ws.compute_structural_xray([w, h, d], &mats, &flags, 8);

        assert_eq!(mats, mats_before);
        assert_eq!(xray.pillar_cells.len(), xray.pillar_stress.len());
        assert_eq!(xray.hotspot_cells.len(), xray.hotspot_mass.len());
        assert!(!xray.pillar_cells.is_empty());
        assert!(!xray.hotspot_cells.is_empty());

        for &s in &xray.pillar_stress {
            assert!((0.0..=1.0).contains(&s), "stress {s} out of [0, 1]");
        }

        let p0_base = idx(11, 1, 11) as i32;
        let p0_pos = xray
            .pillar_cells
            .iter()
            .position(|&c| c == p0_base)
            .expect("pillar base cell must be in pillar_cells");
        assert!(xray.pillar_stress[p0_pos] >= 0.85);

        assert!(xray.hotspot_cells.len() >= 4);
        for (k, &mass) in xray.hotspot_mass.iter().enumerate().take(4) {
            assert!(
                mass >= 120,
                "hotspot {k} mass {mass} too low for a 600-voxel deck on 4 pillars"
            );
        }

        for z in 11..=20 {
            for x in 11..=20 {
                let roof_cell = idx(x, 12, z) as i32;
                assert!(!xray.pillar_cells.contains(&roof_cell));
                assert!(!xray.hotspot_cells.contains(&roof_cell));
            }
        }
    }
}
