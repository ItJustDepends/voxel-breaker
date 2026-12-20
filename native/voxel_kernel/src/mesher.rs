//! `16^3` Greedy-Meshed Voxel Chunk Builder with Baked 4-Corner Smooth AO,
//! Anisotropy-Free Diagonal Quad Flip, and `CUSTOM0` (`RGBA8_UNORM`) Packing.

use godot::builtin::{Color, Vector3};

pub const CHUNK_SIZE: usize = 16;
pub const FLAG_SHIELDED: u8 = 8;

/// Baked AO brightness levels indexed by occluder count (0..=3 -> 0=most occluded, 3=fully open).
const AO_CURVE: [f32; 4] = [0.38, 0.62, 0.82, 1.00];

/// Raw mesh surface buffers produced by the greedy mesher before marshaling into Godot arrays.
#[derive(Debug, Default)]
pub struct ChunkMeshData {
    pub vertices: Vec<Vector3>,
    pub normals: Vec<Vector3>,
    pub colors: Vec<Color>,
    /// Packed `RGBA8_UNORM` bytes (4 bytes per vertex):
    /// - `r`: `mat_style_id` (0..15)
    /// - `g`: `(soot_4b << 4) | damage_4b`
    /// - `b`: `(emissive_4b << 4) | (shielded << 3) | elem_status_3b`
    /// - `a`: `micro_seed` (0..255)
    pub custom0: Vec<u8>,
    pub indices: Vec<i32>,
}

/// Read-only view of the flat `VoxelGrid` state and material LUTs.
pub struct GridView<'a> {
    pub width: usize,
    pub height: usize,
    pub depth: usize,
    pub voxel_size: f32,
    pub materials: &'a [u8],
    pub hp: &'a [u8],
    pub soot: &'a [u8],
    pub flags: &'a [u8],
    pub elem_status: &'a [u8],
    pub mat_colors: &'a [Color],
    pub mat_max_hp: &'a [u8],
    pub mat_style_id: &'a [u8],
    pub mat_emissive: &'a [f32],
}

impl<'a> GridView<'a> {
    #[inline]
    pub fn stride_z(&self) -> usize {
        self.width * self.height
    }

    #[inline]
    pub fn idx(&self, x: usize, y: usize, z: usize) -> usize {
        x + self.width * y + self.stride_z() * z
    }

    #[inline]
    pub fn is_solid_i32(&self, x: i32, y: i32, z: i32) -> bool {
        if x < 0
            || y < 0
            || z < 0
            || x as usize >= self.width
            || y as usize >= self.height
            || z as usize >= self.depth
        {
            return false;
        }
        let i = self.idx(x as usize, y as usize, z as usize);
        self.materials.get(i).copied().unwrap_or(0) != 0
    }
}

/// Merge key for greedy meshing: two adjacent coplanar faces merge iff every field matches.
#[derive(Clone, Copy, PartialEq, Eq, Default)]
struct FaceKey {
    mat_id: u8,
    custom_r: u8,
    custom_g: u8,
    custom_b: u8,
    /// Packed 4-corner AO levels: `ao0 | (ao1 << 2) | (ao2 << 4) | (ao3 << 6)`.
    ao_packed: u8,
}

#[derive(Clone, Copy, PartialEq, Eq)]
struct FaceCell {
    key: FaceKey,
    seed: u8,
}

#[inline]
fn vertex_ao(side1: bool, side2: bool, corner: bool) -> u8 {
    if side1 && side2 {
        0
    } else {
        3 - (side1 as u8 + side2 as u8 + corner as u8)
    }
}

#[inline]
fn cell_seed(x: i32, y: i32, z: i32) -> u8 {
    let h = (x.wrapping_mul(73_856_093))
        ^ (y.wrapping_mul(19_349_663))
        ^ (z.wrapping_mul(83_492_791));
    ((h >> 8) ^ h) as u8
}

#[inline]
fn pack_custom_bytes(
    grid: &GridView<'_>,
    mat_id: u8,
    cell_idx: usize,
) -> (u8, u8, u8) {
    let m = mat_id as usize;
    let style = grid.mat_style_id.get(m).copied().unwrap_or(0) & 0x1F;

    let raw_soot = grid.soot.get(cell_idx).copied().unwrap_or(0);
    // Support both 0..3 soot tiers (scaled 0,5,10,15) and direct 0..15 values.
    let soot_4b = if raw_soot <= 3 {
        raw_soot.saturating_mul(5)
    } else {
        raw_soot.min(15)
    };

    let cur_hp = grid.hp.get(cell_idx).copied().unwrap_or(1);
    let max_hp = grid.mat_max_hp.get(m).copied().unwrap_or(1).max(1);
    let damage_4b = if cur_hp >= max_hp {
        0u8
    } else {
        let missing = (max_hp - cur_hp) as u32;
        ((missing * 15 + (max_hp as u32 / 2)) / max_hp as u32).min(15) as u8
    };

    let em = grid.mat_emissive.get(m).copied().unwrap_or(0.0).max(0.0);
    let emissive_4b = ((em / 4.5) * 15.0).round().clamp(0.0, 15.0) as u8;

    let fl = grid.flags.get(cell_idx).copied().unwrap_or(0);
    let shielded = u8::from((fl & FLAG_SHIELDED) != 0);
    let elem = grid.elem_status.get(cell_idx).copied().unwrap_or(0) & 0x07;

    let r = style;
    let g = (soot_4b << 4) | (damage_4b & 0x0F);
    let b = (emissive_4b << 4) | (shielded << 3) | elem;
    (r, g, b)
}

#[inline]
fn quad_axis_vectors(face: usize) -> ([i32; 3], [i32; 3], [i32; 3], Vector3) {
    // Each face defines:
    //   n = outward normal (integer)
    //   u = first tangent axis in the face plane
    //   v = second tangent axis in the face plane
    // Chosen so that walking (0,0) -> (w,0) -> (w,h) -> (0,h) is CLOCKWISE
    // when viewed from the +n side (Godot ArrayMesh front-face convention):
    //   i.e. cross(v, u) points along +n, so cross(v1-v0, v2-v0) = cross(u, v) = -n.
    match face {
        // +X: normal=(1,0,0), u=(0,1,0), v=(0,0,1) => cross(u,v) = (+1,0,0) -> WAIT!
        // Let's verify: v0=(1,0,0), v1=(1,1,0), v2=(1,1,1):
        //   (v1-v0)=(0,1,0), (v2-v0)=(0,1,1), cross = (1,0,0) = +n (CCW!).
        // To be CW from +n, we want cross(u, v) == -n!
        // +X: u=(0,0,1), v=(0,1,0) => cross(u,v) = (-1,0,0) = -n (CW!).
        0 => ([1, 0, 0], [0, 0, 1], [0, 1, 0], Vector3::new(1.0, 0.0, 0.0)),
        // -X: u=(0,1,0), v=(0,0,1) => cross(u,v) = (+1,0,0) = -n (CW!).
        1 => ([-1, 0, 0], [0, 1, 0], [0, 0, 1], Vector3::new(-1.0, 0.0, 0.0)),
        // +Y: u=(1,0,0), v=(0,0,1) => cross(u,v) = (0,-1,0) = -n (CW!).
        2 => ([0, 1, 0], [1, 0, 0], [0, 0, 1], Vector3::new(0.0, 1.0, 0.0)),
        // -Y: u=(0,0,1), v=(1,0,0) => cross(u,v) = (0,+1,0) = -n (CW!).
        3 => ([0, -1, 0], [0, 0, 1], [1, 0, 0], Vector3::new(0.0, -1.0, 0.0)),
        // +Z: u=(0,1,0), v=(1,0,0) => cross(u,v) = (0,0,-1) = -n (CW!).
        4 => ([0, 0, 1], [0, 1, 0], [1, 0, 0], Vector3::new(0.0, 0.0, 1.0)),
        // -Z: u=(1,0,0), v=(0,1,0) => cross(u,v) = (0,0,+1) = -n (CW!).
        _ => ([0, 0, -1], [1, 0, 0], [0, 1, 0], Vector3::new(0.0, 0.0, -1.0)),
    }
}

#[inline]
fn compute_face_ao(
    grid: &GridView<'_>,
    gx: i32,
    gy: i32,
    gz: i32,
    n: [i32; 3],
    u: [i32; 3],
    v: [i32; 3],
) -> [u8; 4] {
    // Neighbor plane one voxel outside the face.
    let bx = gx + n[0];
    let by = gy + n[1];
    let bz = gz + n[2];

    let s_neg_u = grid.is_solid_i32(bx - u[0], by - u[1], bz - u[2]);
    let s_pos_u = grid.is_solid_i32(bx + u[0], by + u[1], bz + u[2]);
    let s_neg_v = grid.is_solid_i32(bx - v[0], by - v[1], bz - v[2]);
    let s_pos_v = grid.is_solid_i32(bx + v[0], by + v[1], bz + v[2]);

    let c00 = grid.is_solid_i32(bx - u[0] - v[0], by - u[1] - v[1], bz - u[2] - v[2]);
    let c10 = grid.is_solid_i32(bx + u[0] - v[0], by + u[1] - v[1], bz + u[2] - v[2]);
    let c11 = grid.is_solid_i32(bx + u[0] + v[0], by + u[1] + v[1], bz + u[2] + v[2]);
    let c01 = grid.is_solid_i32(bx - u[0] + v[0], by - u[1] + v[1], bz - u[2] + v[2]);

    // Corners matching quad order: 0=(0,0), 1=(w,0), 2=(w,h), 3=(0,h).
    [
        vertex_ao(s_neg_u, s_neg_v, c00),
        vertex_ao(s_pos_u, s_neg_v, c10),
        vertex_ao(s_pos_u, s_pos_v, c11),
        vertex_ao(s_neg_u, s_pos_v, c01),
    ]
}

/// Builds a greedy-meshed `16^3` chunk at chunk coordinates `(cx, cy, cz)`.
///
/// Vertices are emitted in chunk-local world-scaled space (`0..16 * voxel_size`).
#[must_use]
pub fn build_chunk_mesh(grid: &GridView<'_>, cx: usize, cy: usize, cz: usize) -> ChunkMeshData {
    let mut out = ChunkMeshData::default();
    let x0 = cx * CHUNK_SIZE;
    let y0 = cy * CHUNK_SIZE;
    let z0 = cz * CHUNK_SIZE;

    if x0 >= grid.width || y0 >= grid.height || z0 >= grid.depth {
        return out;
    }

    let len_x = (grid.width - x0).min(CHUNK_SIZE);
    let len_y = (grid.height - y0).min(CHUNK_SIZE);
    let len_z = (grid.depth - z0).min(CHUNK_SIZE);

    // Quick empty-chunk reject: scan chunk slice for any non-zero voxel.
    let stride_z = grid.stride_z();
    let mut has_solid = false;
    'empty_check: for lz in 0..len_z {
        let z_off = (z0 + lz) * stride_z;
        for ly in 0..len_y {
            let row = z_off + (y0 + ly) * grid.width + x0;
            if let Some(slice) = grid.materials.get(row..row + len_x)
                && slice.iter().any(|&m| m != 0)
            {
                has_solid = true;
                break 'empty_check;
            }
        }
    }
    if !has_solid {
        return out;
    }

    // Reserve realistic capacity to avoid repeated reallocs.
    out.vertices.reserve(1024);
    out.normals.reserve(1024);
    out.colors.reserve(1024);
    out.custom0.reserve(4096);
    out.indices.reserve(1536);

    let mut mask: [Option<FaceCell>; CHUNK_SIZE * CHUNK_SIZE] = [None; CHUNK_SIZE * CHUNK_SIZE];
    let vs = grid.voxel_size;
    let dims = [len_x, len_y, len_z];
    let base_origin = [x0 as i32, y0 as i32, z0 as i32];

    for face in 0..6 {
        let (n, u, v, normal_vec) = quad_axis_vectors(face);
        let axis_n = if n[0] != 0 { 0 } else if n[1] != 0 { 1 } else { 2 };
        let axis_u = if u[0] != 0 { 0 } else if u[1] != 0 { 1 } else { 2 };
        let axis_v = if v[0] != 0 { 0 } else if v[1] != 0 { 1 } else { 2 };

        let slice_count = dims[axis_n];
        let u_len = dims[axis_u];
        let v_len = dims[axis_v];
        let positive_face = n[axis_n] > 0;

        for d in 0..slice_count {
            mask.fill(None);
            let mut any_in_slice = false;

            for lv in 0..v_len {
                for lu in 0..u_len {
                    let mut local = [0usize; 3];
                    local[axis_n] = d;
                    local[axis_u] = lu;
                    local[axis_v] = lv;

                    let gx = base_origin[0] + local[0] as i32;
                    let gy = base_origin[1] + local[1] as i32;
                    let gz = base_origin[2] + local[2] as i32;
                    let cell_idx = grid.idx(gx as usize, gy as usize, gz as usize);
                    let mat_id = grid.materials.get(cell_idx).copied().unwrap_or(0);
                    if mat_id == 0 {
                        continue;
                    }

                    // Face culling: skip if neighbor along outward normal is solid.
                    if grid.is_solid_i32(gx + n[0], gy + n[1], gz + n[2]) {
                        continue;
                    }

                    let ao = compute_face_ao(grid, gx, gy, gz, n, u, v);
                    let ao_packed = ao[0] | (ao[1] << 2) | (ao[2] << 4) | (ao[3] << 6);
                    let (cr, cg, cb) = pack_custom_bytes(grid, mat_id, cell_idx);

                    mask[lu + lv * CHUNK_SIZE] = Some(FaceCell {
                        key: FaceKey {
                            mat_id,
                            custom_r: cr,
                            custom_g: cg,
                            custom_b: cb,
                            ao_packed,
                        },
                        seed: cell_seed(gx, gy, gz),
                    });
                    any_in_slice = true;
                }
            }

            if !any_in_slice {
                continue;
            }

            // 2D greedy rectangle merge across (lu, lv).
            let plane_d = d + usize::from(positive_face);
            for lv in 0..v_len {
                let mut lu = 0;
                while lu < u_len {
                    let Some(cell) = mask[lu + lv * CHUNK_SIZE] else {
                        lu += 1;
                        continue;
                    };

                    // Greedy width along U.
                    let mut w = 1usize;
                    while lu + w < u_len {
                        if let Some(next) = mask[(lu + w) + lv * CHUNK_SIZE]
                            && next.key == cell.key
                        {
                            w += 1;
                        } else {
                            break;
                        }
                    }

                    // Greedy height along V.
                    let mut h = 1usize;
                    'grow_v: while lv + h < v_len {
                        for k in 0..w {
                            let Some(next) = mask[(lu + k) + (lv + h) * CHUNK_SIZE] else {
                                break 'grow_v;
                            };
                            if next.key != cell.key {
                                break 'grow_v;
                            }
                        }
                        h += 1;
                    }

                    // Clear consumed cells from mask.
                    for dv in 0..h {
                        for du in 0..w {
                            mask[(lu + du) + (lv + dv) * CHUNK_SIZE] = None;
                        }
                    }

                    // Emit merged quad in chunk-local space.
                    let mut p0 = [0.0f32; 3];
                    p0[axis_n] = plane_d as f32 * vs;
                    p0[axis_u] = lu as f32 * vs;
                    p0[axis_v] = lv as f32 * vs;

                    let mut du_vec = [0.0f32; 3];
                    du_vec[axis_u] = w as f32 * vs;
                    let mut dv_vec = [0.0f32; 3];
                    dv_vec[axis_v] = h as f32 * vs;

                    let v0 = Vector3::new(p0[0], p0[1], p0[2]);
                    let v1 = Vector3::new(p0[0] + du_vec[0], p0[1] + du_vec[1], p0[2] + du_vec[2]);
                    let v2 = Vector3::new(
                        p0[0] + du_vec[0] + dv_vec[0],
                        p0[1] + du_vec[1] + dv_vec[1],
                        p0[2] + du_vec[2] + dv_vec[2],
                    );
                    let v3 = Vector3::new(p0[0] + dv_vec[0], p0[1] + dv_vec[1], p0[2] + dv_vec[2]);

                    let base_col = grid
                        .mat_colors
                        .get(cell.key.mat_id as usize)
                        .copied()
                        .unwrap_or(Color::WHITE);

                    let ao0 = (cell.key.ao_packed & 0x03) as usize;
                    let ao1 = ((cell.key.ao_packed >> 2) & 0x03) as usize;
                    let ao2 = ((cell.key.ao_packed >> 4) & 0x03) as usize;
                    let ao3 = ((cell.key.ao_packed >> 6) & 0x03) as usize;

                    let base_vert = out.vertices.len() as i32;
                    out.vertices.extend_from_slice(&[v0, v1, v2, v3]);
                    out.normals.extend_from_slice(&[normal_vec; 4]);
                    out.colors.extend_from_slice(&[
                        Color::from_rgba(base_col.r, base_col.g, base_col.b, AO_CURVE[ao0]),
                        Color::from_rgba(base_col.r, base_col.g, base_col.b, AO_CURVE[ao1]),
                        Color::from_rgba(base_col.r, base_col.g, base_col.b, AO_CURVE[ao2]),
                        Color::from_rgba(base_col.r, base_col.g, base_col.b, AO_CURVE[ao3]),
                    ]);
                    for _ in 0..4 {
                        out.custom0.extend_from_slice(&[
                            cell.key.custom_r,
                            cell.key.custom_g,
                            cell.key.custom_b,
                            cell.seed,
                        ]);
                    }

                    // Anisotropy-free diagonal flip: split along the brighter/matching AO diagonal
                    // while preserving CW winding on every triangle.
                    if ao0 + ao2 > ao1 + ao3 {
                        out.indices.extend_from_slice(&[
                            base_vert,
                            base_vert + 1,
                            base_vert + 2,
                            base_vert,
                            base_vert + 2,
                            base_vert + 3,
                        ]);
                    } else {
                        out.indices.extend_from_slice(&[
                            base_vert + 1,
                            base_vert + 2,
                            base_vert + 3,
                            base_vert + 1,
                            base_vert + 3,
                            base_vert,
                        ]);
                    }

                    lu += w;
                }
            }
        }
    }

    out
}

/// Builds a face-culled, COM-centered mesh for a detached falling island of voxel cells.
#[must_use]
pub fn build_island_mesh(
    cells: &[i32],
    grid: &GridView<'_>,
    com_grid_space: Vector3,
) -> ChunkMeshData {
    let mut out = ChunkMeshData::default();
    if cells.is_empty() || grid.width == 0 || grid.height == 0 || grid.depth == 0 {
        return out;
    }

    // Build a fast local bounding-box occupancy table for O(1) internal face culling.
    let stride_z = grid.stride_z();
    let total = stride_z * grid.depth;

    let mut min_x = grid.width;
    let mut min_y = grid.height;
    let mut min_z = grid.depth;
    let mut max_x = 0usize;
    let mut max_y = 0usize;
    let mut max_z = 0usize;

    for &raw_idx in cells {
        if raw_idx < 0 || raw_idx as usize >= total {
            continue;
        }
        let i = raw_idx as usize;
        let z = i / stride_z;
        let rem = i - z * stride_z;
        let y = rem / grid.width;
        let x = rem - y * grid.width;
        min_x = min_x.min(x);
        min_y = min_y.min(y);
        min_z = min_z.min(z);
        max_x = max_x.max(x);
        max_y = max_y.max(y);
        max_z = max_z.max(z);
    }

    if min_x > max_x || min_y > max_y || min_z > max_z {
        return out;
    }

    let bw = max_x - min_x + 1;
    let bh = max_y - min_y + 1;
    let bd = max_z - min_z + 1;
    let b_stride_z = bw * bh;
    let mut occ = vec![0u8; b_stride_z * bd];

    for &raw_idx in cells {
        if raw_idx < 0 || raw_idx as usize >= total {
            continue;
        }
        let i = raw_idx as usize;
        let mat = grid.materials.get(i).copied().unwrap_or(0);
        if mat == 0 {
            continue;
        }
        let z = i / stride_z;
        let rem = i - z * stride_z;
        let y = rem / grid.width;
        let x = rem - y * grid.width;
        occ[(x - min_x) + bw * (y - min_y) + b_stride_z * (z - min_z)] = mat;
    }

    let is_local_solid = |lx: i32, ly: i32, lz: i32| -> bool {
        if lx < 0 || ly < 0 || lz < 0 || lx as usize >= bw || ly as usize >= bh || lz as usize >= bd
        {
            return false;
        }
        occ[lx as usize + bw * (ly as usize) + b_stride_z * (lz as usize)] != 0
    };

    let vs = grid.voxel_size;
    for &raw_idx in cells {
        if raw_idx < 0 || raw_idx as usize >= total {
            continue;
        }
        let i = raw_idx as usize;
        let mat_id = grid.materials.get(i).copied().unwrap_or(0);
        if mat_id == 0 {
            continue;
        }
        let z = i / stride_z;
        let rem = i - z * stride_z;
        let y = rem / grid.width;
        let x = rem - y * grid.width;

        let lx = (x - min_x) as i32;
        let ly = (y - min_y) as i32;
        let lz = (z - min_z) as i32;
        let base_col = grid
            .mat_colors
            .get(mat_id as usize)
            .copied()
            .unwrap_or(Color::WHITE);
        let (cr, cg, cb) = pack_custom_bytes(grid, mat_id, i);
        let seed = cell_seed(x as i32, y as i32, z as i32);

        for face in 0..6 {
            let (n, u, v, normal_vec) = quad_axis_vectors(face);
            if is_local_solid(lx + n[0], ly + n[1], lz + n[2]) {
                continue;
            }

            let bx = lx + n[0];
            let by = ly + n[1];
            let bz = lz + n[2];
            let s_nu = is_local_solid(bx - u[0], by - u[1], bz - u[2]);
            let s_pu = is_local_solid(bx + u[0], by + u[1], bz + u[2]);
            let s_nv = is_local_solid(bx - v[0], by - v[1], bz - v[2]);
            let s_pv = is_local_solid(bx + v[0], by + v[1], bz + v[2]);
            let ao = [
                vertex_ao(
                    s_nu,
                    s_nv,
                    is_local_solid(bx - u[0] - v[0], by - u[1] - v[1], bz - u[2] - v[2]),
                ),
                vertex_ao(
                    s_pu,
                    s_nv,
                    is_local_solid(bx + u[0] - v[0], by + u[1] - v[1], bz + u[2] - v[2]),
                ),
                vertex_ao(
                    s_pu,
                    s_pv,
                    is_local_solid(bx + u[0] + v[0], by + u[1] + v[1], bz + u[2] + v[2]),
                ),
                vertex_ao(
                    s_nu,
                    s_pv,
                    is_local_solid(bx - u[0] + v[0], by - u[1] + v[1], bz - u[2] + v[2]),
                ),
            ];

            let ox = x as f32 - com_grid_space.x + f32::from(n[0] > 0);
            let oy = y as f32 - com_grid_space.y + f32::from(n[1] > 0);
            let oz = z as f32 - com_grid_space.z + f32::from(n[2] > 0);

            let v0 = Vector3::new(ox * vs, oy * vs, oz * vs);
            let du = Vector3::new(u[0] as f32 * vs, u[1] as f32 * vs, u[2] as f32 * vs);
            let dv = Vector3::new(v[0] as f32 * vs, v[1] as f32 * vs, v[2] as f32 * vs);
            let v1 = v0 + du;
            let v2 = v0 + du + dv;
            let v3 = v0 + dv;

            let base_vert = out.vertices.len() as i32;
            out.vertices.extend_from_slice(&[v0, v1, v2, v3]);
            out.normals.extend_from_slice(&[normal_vec; 4]);
            for k in 0..4 {
                out.colors.push(Color::from_rgba(
                    base_col.r,
                    base_col.g,
                    base_col.b,
                    AO_CURVE[ao[k] as usize],
                ));
                out.custom0.extend_from_slice(&[cr, cg, cb, seed]);
            }

            if ao[0] + ao[2] > ao[1] + ao[3] {
                out.indices.extend_from_slice(&[
                    base_vert,
                    base_vert + 1,
                    base_vert + 2,
                    base_vert,
                    base_vert + 2,
                    base_vert + 3,
                ]);
            } else {
                out.indices.extend_from_slice(&[
                    base_vert + 1,
                    base_vert + 2,
                    base_vert + 3,
                    base_vert + 1,
                    base_vert + 3,
                    base_vert,
                ]);
            }
        }
    }

    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn all_six_faces_have_clockwise_godot_winding() {
        let mut mats = vec![0u8; 4 * 4 * 4];
        let hp = vec![1u8; 64];
        let soot = vec![0u8; 64];
        let flags = vec![0u8; 64];
        let elem = vec![0u8; 64];
        let colors = vec![Color::BLACK, Color::WHITE];
        let max_hp = vec![0u8, 1u8];
        let style = vec![0u8, 2u8];
        let emissive = vec![0.0f32, 0.0f32];
        // Single voxel at (1, 1, 1)
        let idx = |x: usize, y: usize, z: usize| x + 4 * y + 16 * z;
        mats[idx(1, 1, 1)] = 1;

        let view = GridView {
            width: 4,
            height: 4,
            depth: 4,
            voxel_size: 0.46875,
            materials: &mats,
            hp: &hp,
            soot: &soot,
            flags: &flags,
            elem_status: &elem,
            mat_colors: &colors,
            mat_max_hp: &max_hp,
            mat_style_id: &style,
            mat_emissive: &emissive,
        };

        let mesh = build_chunk_mesh(&view, 0, 0, 0);
        assert_eq!(mesh.vertices.len(), 24);
        assert_eq!(mesh.indices.len(), 36);
        assert_eq!(mesh.custom0.len(), 96);

        for tri in mesh.indices.as_chunks::<3>().0 {
            let a = mesh.vertices[tri[0] as usize];
            let b = mesh.vertices[tri[1] as usize];
            let c = mesh.vertices[tri[2] as usize];
            let n = mesh.normals[tri[0] as usize];
            // Godot CW front face: cross(c - a, b - a) aligns with +normal.
            let cw_normal = (c - a).cross(b - a);
            assert!(
                cw_normal.dot(n) > 0.0,
                "triangle winding inverted for normal {:?}: got {:?}",
                n,
                cw_normal
            );
        }
    }

    #[test]
    fn greedy_merges_flat_slab_into_single_top_quad() {
        let mut mats = vec![0u8; 16 * 16 * 16];
        let hp = vec![1u8; 4096];
        let soot = vec![0u8; 4096];
        let flags = vec![0u8; 4096];
        let elem = vec![0u8; 4096];
        let colors = vec![Color::BLACK, Color::WHITE];
        let max_hp = vec![0u8, 1u8];
        let style = vec![0u8, 1u8];
        let emissive = vec![0.0f32, 0.0f32];

        for z in 0..8 {
            for x in 0..8 {
                mats[x + 256 * z] = 1; // y = 0 slab
            }
        }
        let view = GridView {
            width: 16,
            height: 16,
            depth: 16,
            voxel_size: 0.46875,
            materials: &mats,
            hp: &hp,
            soot: &soot,
            flags: &flags,
            elem_status: &elem,
            mat_colors: &colors,
            mat_max_hp: &max_hp,
            mat_style_id: &style,
            mat_emissive: &emissive,
        };
        let mesh = build_chunk_mesh(&view, 0, 0, 0);
        // 8x8x1 flat slab should merge to 6 quads total = 24 vertices!
        assert_eq!(mesh.vertices.len(), 24);
        assert_eq!(mesh.indices.len(), 36);
    }
}
