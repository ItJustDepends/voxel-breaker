//! Two-Tier Structural Support & Detached Island Collapse Solver.
//!
//! - **Tier 1 (Local Gravity-Biased Ground Probe)**: For each surviving crater-neighbor seed,
//!   runs a downward-first deque search (`-Y` pushed to front) up to `LOCAL_PROBE_CAP`.
//!   Reaching `y == 0` or `FLAG_ANCHOR` proves ground support in `O(height)` steps.
//! - **Tier 2 (Full-Grid Bitset Ground-Up BFS)**: When a component exceeds `LOCAL_PROBE_CAP`
//!   without hitting an anchor, runs a ~30 KB L1-resident bitset flood from all anchored cells
//!   and extracts every unsupported connected island cleanly.

use std::collections::VecDeque;

pub const FLAG_TERRAIN: u8 = 2;
pub const FLAG_ANCHOR: u8 = 4;
const LOCAL_PROBE_CAP: usize = 16_384;
const MAX_PILLAR_CELLS: usize = 2048;
const MIN_PILLAR_LOAD: f32 = 4.0;
const HOTSPOT_MIN_DIST_SQ: i32 = 9; // >= 3 voxels apart

/// Read-only structural load & keystone leverage snapshot for X-Ray overlay rendering.
#[derive(Debug, Default)]
pub struct StructuralXrayResult {
    pub pillar_cells: Vec<i32>,
    pub pillar_stress: Vec<f32>,
    pub hotspot_cells: Vec<i32>,
    pub hotspot_mass: Vec<i32>,
}

/// Reusable scratch buffers so structural BFS never allocates on steady ticks.
#[derive(Default)]
pub struct CollapseWorkspace {
    visited_gen: Vec<u32>,
    current_gen: u32,
    supported_bits: Vec<u64>,
    queue: VecDeque<u32>,
    linear_queue: Vec<u32>,
    component_buf: Vec<i32>,
    xray_dist: Vec<u16>,
    xray_load: Vec<f32>,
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

    /// Finds all detached voxel islands unsupported by `y == 0` or `FLAG_ANCHOR`.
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

        let mut needs_global = seeds.is_empty();
        // Track seeds already confirmed detached or grounded across Tier 1 probes.
        let global_seen_gen = self.next_gen();
        let grounded_gen = self.next_gen();

        if !seeds.is_empty() {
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

                // Quick anchor check on seed itself.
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

                    // Horizontal & upward neighbors pushed to back.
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
                            if ng == grounded_gen
                                || ny == 0
                                || (flags[next_idx] & FLAG_ANCHOR) != 0
                            {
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
                    needs_global = true;
                    break;
                }

                if grounded {
                    // Memoize proven-grounded cells so sibling crater-rim seeds short-circuit in O(1).
                    for &ci in &self.component_buf {
                        self.visited_gen[ci as usize] = grounded_gen;
                    }
                } else if !self.component_buf.is_empty() {
                    // Mark all cells in this confirmed detached island so sibling seeds skip it.
                    for &ci in &self.component_buf {
                        self.visited_gen[ci as usize] = global_seen_gen;
                    }
                    islands.push(self.component_buf.clone());
                }
            }
        }

        if needs_global {
            islands = self.run_global_bitset_bfs(width, height, depth, materials, flags);
        }

        // Largest detached islands first so mega-towers claim FallingBodyPool slots first.
        islands.sort_unstable_by_key(|c| std::cmp::Reverse(c.len()));
        if islands.len() > max_islands {
            islands.truncate(max_islands);
        }
        islands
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
            // y == 0 row
            for x in 0..width {
                let i = z_off + x;
                if materials[i] != 0 {
                    self.set_bit(i);
                    self.linear_queue.push(i as u32);
                }
            }
            // Explicit FLAG_ANCHOR cells above y == 0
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

        // Fast linear BFS marking every grounded cell in the bitset.
        let mut head = 0usize;
        while head < self.linear_queue.len() {
            let curr = self.linear_queue[head] as usize;
            head += 1;

            let z = curr / stride_z;
            let rem = curr - z * stride_z;
            let y = rem / width;
            let x = rem - y * width;

            if x > 0 {
                let n = curr - 1;
                if materials[n] != 0 && !self.get_bit(n) {
                    self.set_bit(n);
                    self.linear_queue.push(n as u32);
                }
            }
            if x + 1 < width {
                let n = curr + 1;
                if materials[n] != 0 && !self.get_bit(n) {
                    self.set_bit(n);
                    self.linear_queue.push(n as u32);
                }
            }
            if y > 0 {
                let n = curr - width;
                if materials[n] != 0 && !self.get_bit(n) {
                    self.set_bit(n);
                    self.linear_queue.push(n as u32);
                }
            }
            if y + 1 < height {
                let n = curr + width;
                if materials[n] != 0 && !self.get_bit(n) {
                    self.set_bit(n);
                    self.linear_queue.push(n as u32);
                }
            }
            if z > 0 {
                let n = curr - stride_z;
                if materials[n] != 0 && !self.get_bit(n) {
                    self.set_bit(n);
                    self.linear_queue.push(n as u32);
                }
            }
            if z + 1 < depth {
                let n = curr + stride_z;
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

        // Seed all anchored cells (y == 0 or FLAG_ANCHOR) at distance 0.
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
        // Walk BFS order in reverse (furthest-from-ground roof voxels first -> ground last).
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

            // Directly-below support carries dominant gravity compression weight.
            if y > 0 {
                let n = curr - width;
                if materials[n] != 0 && self.xray_dist[n] < d_curr {
                    sup_idx[sup_cnt] = n;
                    sup_w[sup_cnt] = 4.0;
                    sum_w += 4.0;
                    sup_cnt += 1;
                }
            }
            if x > 0 {
                let n = curr - 1;
                if materials[n] != 0 && self.xray_dist[n] < d_curr {
                    sup_idx[sup_cnt] = n;
                    sup_w[sup_cnt] = 1.0;
                    sum_w += 1.0;
                    sup_cnt += 1;
                }
            }
            if x + 1 < width {
                let n = curr + 1;
                if materials[n] != 0 && self.xray_dist[n] < d_curr {
                    sup_idx[sup_cnt] = n;
                    sup_w[sup_cnt] = 1.0;
                    sum_w += 1.0;
                    sup_cnt += 1;
                }
            }
            if z > 0 {
                let n = curr - stride_z;
                if materials[n] != 0 && self.xray_dist[n] < d_curr {
                    sup_idx[sup_cnt] = n;
                    sup_w[sup_cnt] = 1.0;
                    sum_w += 1.0;
                    sup_cnt += 1;
                }
            }
            if z + 1 < depth {
                let n = curr + stride_z;
                if materials[n] != 0 && self.xray_dist[n] < d_curr {
                    sup_idx[sup_cnt] = n;
                    sup_w[sup_cnt] = 1.0;
                    sum_w += 1.0;
                    sup_cnt += 1;
                }
            }
            if y + 1 < height {
                let n = curr + width;
                if materials[n] != 0 && self.xray_dist[n] < d_curr {
                    sup_idx[sup_cnt] = n;
                    sup_w[sup_cnt] = 0.5;
                    sum_w += 0.5;
                    sup_cnt += 1;
                }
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

    #[test]
    fn severing_arch_pillars_detaches_span_only() {
        let (w, h, d) = (16, 12, 8);
        let mut mats = vec![0u8; w * h * d];
        let flags = vec![0u8; w * h * d];

        // Ground at y = 0
        for x in 0..w {
            mats[x + (w * h) * 4] = 1;
        }
        // Left pillar (x=2, y=1..5) and right pillar (x=10, y=1..5)
        for y in 1..=5 {
            mats[2 + w * y + (w * h) * 4] = 2;
            mats[10 + w * y + (w * h) * 4] = 2;
        }
        // Bridge span at y=6, x=2..=10
        for x in 2..=10 {
            mats[x + w * 6 + (w * h) * 4] = 3;
        }

        let mut ws = CollapseWorkspace::default();
        // Intact: nothing detached.
        let seed = (6 + w * 6 + (w * h) * 4) as i32;
        assert!(ws
            .find_detached_islands([w, h, d], &mats, &flags, &[seed], 8)
            .is_empty());

        // Cut left pillar only: still supported by right pillar!
        mats[2 + w * 2 + (w * h) * 4] = 0;
        assert!(ws
            .find_detached_islands([w, h, d], &mats, &flags, &[seed], 8)
            .is_empty());

        // Cut right pillar: upper arch + top stubs detach!
        mats[10 + w * 2 + (w * h) * 4] = 0;
        let islands = ws.find_detached_islands([w, h, d], &mats, &flags, &[seed], 8);
        assert_eq!(islands.len(), 1);
        // 9 span cells + 3 left stub cells (y=3,4,5) + 3 right stub cells (y=3,4,5) = 15 cells
        assert_eq!(islands[0].len(), 15);
    }

    #[test]
    fn column_removal_detaches_entire_upper_tower_section_in_one_drop() {
        let (w, h, d) = (64, 32, 80);
        let stride_z = w * h;
        let mut mats = vec![0u8; stride_z * d];
        let flags = vec![0u8; stride_z * d];
        let idx = |x: usize, y: usize, z: usize| x + w * y + stride_z * z;

        // Bedrock ground at y = 0
        for z in 20..60 {
            for x in 10..54 {
                mats[idx(x, 0, z)] = 1;
            }
        }

        // Four corner support piers (2x2 footprint each, y = 1..=6) holding up a massive
        // 16x16x16 upper tower section (4,096+ voxels, y = 7..=22, x = 20..36, z = 30..46).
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

        // Adjacent grounded control pillar that must stay standing.
        for y in 1..=14 {
            mats[idx(50, y, 40)] = 2;
        }

        let mut ws = CollapseWorkspace::default();
        let mut seeds = Vec::new();
        for &(px, pz) in &piers {
            seeds.push(idx(px, 7, pz) as i32);
        }
        seeds.push(idx(50, 14, 40) as i32);

        // Intact: nothing detaches.
        assert!(ws
            .find_detached_islands([w, h, d], &mats, &flags, &seeds, 16)
            .is_empty());

        // Cut first 3 piers: tower still supported by 4th pier.
        for &(px, pz) in &piers[..3] {
            for y in 2..=4 {
                for dz in 0..2 {
                    for dx in 0..2 {
                        mats[idx(px + dx, y, pz + dz)] = 0;
                    }
                }
            }
        }
        assert!(ws
            .find_detached_islands([w, h, d], &mats, &flags, &seeds, 16)
            .is_empty());

        // Cut the 4th pier: the entire 4,096+ voxel upper tower + 4 upper pier stubs (32 voxels)
        // must detach cleanly in ONE drop while keeping the grounded control pillar intact!
        let (px, pz) = piers[3];
        for y in 2..=4 {
            for dz in 0..2 {
                for dx in 0..2 {
                    mats[idx(px + dx, y, pz + dz)] = 0;
                }
            }
        }
        let islands = ws.find_detached_islands([w, h, d], &mats, &flags, &seeds, 16);
        assert_eq!(islands.len(), 1, "entire upper tower should detach as 1 cohesive island");
        // 4,096 upper tower voxels + 4 piers * 4 cells/layer * 2 stub layers (y=5,6) = 4,128
        assert_eq!(islands[0].len(), upper_tower_voxels + 32);
        // Control pillar must NOT be in the detached island.
        let control_top = idx(50, 14, 40) as i32;
        assert!(!islands[0].contains(&control_top));
    }

    #[test]
    fn structural_xray_highlights_load_bearing_pillars_and_excludes_free_roof_voxels() {
        let (w, h, d) = (32, 24, 32);
        let stride_z = w * h;
        let mut mats = vec![0u8; stride_z * d];
        let flags = vec![0u8; stride_z * d];
        let idx = |x: usize, y: usize, z: usize| x + w * y + stride_z * z;

        // Bedrock floor at y = 0.
        for z in 4..28 {
            for x in 4..28 {
                mats[idx(x, 0, z)] = 1;
            }
        }

        // Four narrow 1x1 load-bearing pillars (y = 1..=6) holding up a heavy 10x6x10 upper deck
        // (600 voxels, y = 7..=12, x = 11..=20, z = 11..=20).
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

        // Strictly read-only (zero grid mutation).
        assert_eq!(mats, mats_before);
        assert_eq!(xray.pillar_cells.len(), xray.pillar_stress.len());
        assert_eq!(xray.hotspot_cells.len(), xray.hotspot_mass.len());
        assert!(!xray.pillar_cells.is_empty(), "must detect load-bearing pillar cells");
        assert!(!xray.hotspot_cells.is_empty(), "must detect keystone hotspots");

        // All stress values must be normalized in [0.0, 1.0].
        for &s in &xray.pillar_stress {
            assert!((0.0..=1.0).contains(&s), "stress {s} out of [0, 1]");
        }

        // Pillar base cells (y = 1) must appear with high stress (>= 0.85) and large hotspot mass.
        let p0_base = idx(11, 1, 11) as i32;
        let p0_pos = xray
            .pillar_cells
            .iter()
            .position(|&c| c == p0_base)
            .expect("pillar base cell must be in pillar_cells");
        assert!(
            xray.pillar_stress[p0_pos] >= 0.85,
            "pillar base stress should be near 1.0, got {}",
            xray.pillar_stress[p0_pos]
        );

        // Top 4 hotspots should capture all 4 corner pillars with ~150+ voxels of supported mass each.
        assert!(
            xray.hotspot_cells.len() >= 4,
            "expected at least 4 separated pillar hotspots, got {}",
            xray.hotspot_cells.len()
        );
        for (k, &mass) in xray.hotspot_mass.iter().enumerate().take(4) {
            assert!(
                mass >= 120,
                "hotspot {k} mass {mass} too low for a 600-voxel deck on 4 pillars"
            );
        }

        // Free roof voxels at y = 12 carry zero load above them -> must NOT appear in pillars/hotspots!
        for z in 11..=20 {
            for x in 11..=20 {
                let roof_cell = idx(x, 12, z) as i32;
                assert!(
                    !xray.pillar_cells.contains(&roof_cell),
                    "free roof voxel ({x}, 12, {z}) should not be marked as load-bearing"
                );
                assert!(
                    !xray.hotspot_cells.contains(&roof_cell),
                    "free roof voxel ({x}, 12, {z}) should not be marked as a hotspot"
                );
            }
        }
    }
}
