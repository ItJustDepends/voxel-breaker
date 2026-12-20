//! Two-Tier Structural Support & Detached Island Collapse Solver.
//!
//! - **Tier 1 (Local Gravity-Biased Ground Probe)**: For each surviving crater-neighbor seed,
//!   runs a downward-first deque search (`-Y` pushed to front) up to `LOCAL_PROBE_CAP`.
//!   Reaching `y == 0` or `FLAG_ANCHOR` proves ground support in `O(height)` steps.
//! - **Tier 2 (Full-Grid Bitset Ground-Up BFS)**: When a component exceeds `LOCAL_PROBE_CAP`
//!   without hitting an anchor, runs a ~30 KB L1-resident bitset flood from all anchored cells
//!   and extracts every unsupported connected island cleanly.

use std::collections::VecDeque;

pub const FLAG_ANCHOR: u8 = 4;
const LOCAL_PROBE_CAP: usize = 4096;

/// Reusable scratch buffers so structural BFS never allocates on steady ticks.
#[derive(Default)]
pub struct CollapseWorkspace {
    visited_gen: Vec<u32>,
    current_gen: u32,
    supported_bits: Vec<u64>,
    queue: VecDeque<usize>,
    linear_queue: Vec<usize>,
    component_buf: Vec<i32>,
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
        // Track seeds already confirmed detached across Tier 1 probes.
        let global_seen_gen = self.next_gen();

        if !seeds.is_empty() {
            for &raw_seed in seeds {
                if raw_seed < 0 || raw_seed as usize >= total {
                    continue;
                }
                let start = raw_seed as usize;
                if materials[start] == 0 {
                    continue;
                }
                if self.visited_gen[start] == global_seen_gen {
                    continue;
                }

                // Quick anchor check on seed itself.
                let start_y = (start % stride_z) / width;
                if start_y == 0 || (flags[start] & FLAG_ANCHOR) != 0 {
                    continue;
                }

                let probe_gen = self.next_gen();
                self.queue.clear();
                self.component_buf.clear();
                self.queue.push_back(start);
                self.visited_gen[start] = probe_gen;

                let mut grounded = false;
                let mut exceeded_cap = false;

                while let Some(curr) = self.queue.pop_front() {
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
                        if materials[down] != 0 && self.visited_gen[down] != probe_gen {
                            if y - 1 == 0 || (flags[down] & FLAG_ANCHOR) != 0 {
                                grounded = true;
                                break;
                            }
                            self.visited_gen[down] = probe_gen;
                            self.queue.push_front(down);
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
                        if materials[next_idx] != 0 && self.visited_gen[next_idx] != probe_gen {
                            if ny == 0 || (flags[next_idx] & FLAG_ANCHOR) != 0 {
                                grounded = true;
                                break;
                            }
                            self.visited_gen[next_idx] = probe_gen;
                            self.queue.push_back(next_idx);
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

                if !grounded && !self.component_buf.is_empty() {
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
                    self.linear_queue.push(i);
                }
            }
            // Explicit FLAG_ANCHOR cells above y == 0
            for y in 1..height {
                let row_off = z_off + y * width;
                for x in 0..width {
                    let i = row_off + x;
                    if materials[i] != 0 && (flags[i] & FLAG_ANCHOR) != 0 && !self.get_bit(i) {
                        self.set_bit(i);
                        self.linear_queue.push(i);
                    }
                }
            }
        }

        // Fast linear BFS marking every grounded cell in the 30 KB bitset.
        let mut head = 0usize;
        while head < self.linear_queue.len() {
            let curr = self.linear_queue[head];
            head += 1;

            let z = curr / stride_z;
            let rem = curr - z * stride_z;
            let y = rem / width;
            let x = rem - y * width;

            if x > 0 {
                let n = curr - 1;
                if materials[n] != 0 && !self.get_bit(n) {
                    self.set_bit(n);
                    self.linear_queue.push(n);
                }
            }
            if x + 1 < width {
                let n = curr + 1;
                if materials[n] != 0 && !self.get_bit(n) {
                    self.set_bit(n);
                    self.linear_queue.push(n);
                }
            }
            if y > 0 {
                let n = curr - width;
                if materials[n] != 0 && !self.get_bit(n) {
                    self.set_bit(n);
                    self.linear_queue.push(n);
                }
            }
            if y + 1 < height {
                let n = curr + width;
                if materials[n] != 0 && !self.get_bit(n) {
                    self.set_bit(n);
                    self.linear_queue.push(n);
                }
            }
            if z > 0 {
                let n = curr - stride_z;
                if materials[n] != 0 && !self.get_bit(n) {
                    self.set_bit(n);
                    self.linear_queue.push(n);
                }
            }
            if z + 1 < depth {
                let n = curr + stride_z;
                if materials[n] != 0 && !self.get_bit(n) {
                    self.set_bit(n);
                    self.linear_queue.push(n);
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
            self.linear_queue.push(i);
            self.visited_gen[i] = island_gen;
            let mut q_head = 0usize;

            while q_head < self.linear_queue.len() {
                let curr = self.linear_queue[q_head];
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
                        self.linear_queue.push(n);
                    }
                }
            }
            islands.push(comp);
        }

        islands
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
}
