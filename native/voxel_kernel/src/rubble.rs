//! 60 Hz Terrain-Colliding Persistent Voxel Rubble Physics Kernel.
//!
//! Steps up to 3,000 tumbling micro-voxel shards against the flat `VoxelGrid.materials`
//! occupancy array with axis-separated bounce, 3D crater pile-height mounding, sleep transitions,
//! and single-buffer `MultiMesh` float packing (16 floats/instance: 12 transform + 4 RGBA color).

use godot::builtin::{Basis, Color, Vector3};

pub const STATE_DEAD: u8 = 0;
pub const STATE_ACTIVE: u8 = 1;
pub const STATE_SLEEPING: u8 = 2;

const GRAVITY: f32 = 28.0;
const RESTITUTION: f32 = 0.36;
const FLOOR_FRICTION: f32 = 0.74;
const SPIN_DAMPING: f32 = 0.68;
const SLEEP_SPEED_SQ: f32 = 0.14;
const SLEEP_TIME_REQ: f32 = 0.18;
const MAX_PILE_PER_CELL: u8 = 6;
const PILE_Y_FACTOR: f32 = 0.24;

/// Bounce audio sample emitted for rate-limited granular debris clatter (`AudioManager`).
#[derive(Clone, Copy, Debug)]
pub struct RubbleBounceSample {
    pub pos: Vector3,
    pub speed: f32,
}

#[derive(Default)]
pub struct RubbleStepResult {
    pub active_count: usize,
    pub sleeping_count: usize,
    pub bounces: Vec<RubbleBounceSample>,
}

/// Deterministic micro-offset inside a cell so stacked rubble forms organic 3D crater mounds.
#[inline]
fn pile_jitter(slot: usize, voxel_size: f32) -> (f32, f32) {
    let h = (slot as u32).wrapping_mul(2_654_435_761);
    let span = voxel_size * 0.52;
    let jx = ((h & 0xFF) as f32 / 255.0 - 0.5) * span;
    let jz = (((h >> 8) & 0xFF) as f32 / 255.0 - 0.5) * span;
    (jx, jz)
}

#[inline]
fn snap_to_flat_yaw_basis(axis: Vector3, angle: f32, scale: f32) -> Basis {
    // Project spin into a flat-lying yaw angle so settled bricks sit believably on crater floors.
    let yaw = (angle + axis.x * 2.0 + axis.z * 3.0).rem_euclid(std::f32::consts::TAU);
    let (s, c) = yaw.sin_cos();
    Basis::from_cols(
        Vector3::new(c * scale, 0.0, s * scale),
        Vector3::new(0.0, scale, 0.0),
        Vector3::new(-s * scale, 0.0, c * scale),
    )
}

#[inline]
fn write_instance_buffer(out: &mut [f32], slot: usize, basis: Basis, pos: Vector3, color: Color) {
    let base = slot * 16;
    if base + 16 > out.len() {
        return;
    }
    // Godot MultiMesh TRANSFORM_3D row-major 3x4 + RGBA color.
    out[base] = basis.rows[0].x;
    out[base + 1] = basis.rows[0].y;
    out[base + 2] = basis.rows[0].z;
    out[base + 3] = pos.x;

    out[base + 4] = basis.rows[1].x;
    out[base + 5] = basis.rows[1].y;
    out[base + 6] = basis.rows[1].z;
    out[base + 7] = pos.y;

    out[base + 8] = basis.rows[2].x;
    out[base + 9] = basis.rows[2].y;
    out[base + 10] = basis.rows[2].z;
    out[base + 11] = pos.z;

    out[base + 12] = color.r;
    out[base + 13] = color.g;
    out[base + 14] = color.b;
    out[base + 15] = color.a;
}

struct RubbleGrid<'a> {
    width: usize,
    height: usize,
    depth: usize,
    stride_z: usize,
    materials: &'a [u8],
}

impl RubbleGrid<'_> {
    #[inline]
    fn is_solid(&self, cx: i32, cy: i32, cz: i32) -> bool {
        if cx < 0
            || cy < 0
            || cz < 0
            || cx as usize >= self.width
            || cy as usize >= self.height
            || cz as usize >= self.depth
        {
            return false;
        }
        let idx = cx as usize + self.width * (cy as usize) + self.stride_z * (cz as usize);
        self.materials.get(idx).copied().unwrap_or(0) != 0
    }
}

#[allow(clippy::too_many_arguments)]
#[must_use]
pub fn step_rubble_batch(
    count: usize,
    dt: f32,
    width: usize,
    height: usize,
    depth: usize,
    origin: Vector3,
    voxel_size: f32,
    court_min: Vector3,
    court_max: Vector3,
    apron_ground_y: f32,
    materials: &[u8],
    pile_height: &mut [u8],
    pos: &mut [Vector3],
    vel: &mut [Vector3],
    axis: &[Vector3],
    angle: &mut [f32],
    spin: &mut [f32],
    scale: &[f32],
    color: &[Color],
    sleep_timer: &mut [f32],
    state: &mut [u8],
    settled_cell: &mut [i32],
    mm_buffer: &mut [f32],
) -> RubbleStepResult {
    let mut res = RubbleStepResult::default();
    if count == 0 || dt <= 0.0 || voxel_size <= 0.01 {
        return res;
    }

    let n = count
        .min(pos.len())
        .min(vel.len())
        .min(axis.len())
        .min(angle.len())
        .min(spin.len())
        .min(scale.len())
        .min(color.len())
        .min(sleep_timer.len())
        .min(state.len())
        .min(settled_cell.len())
        .min(mm_buffer.len() / 16);

    let inv_vs = 1.0 / voxel_size;
    let stride_z = width * height;
    let grid = RubbleGrid {
        width,
        height,
        depth,
        stride_z,
        materials,
    };
    let half_r = voxel_size * 0.42;
    let pile_y_step = voxel_size * PILE_Y_FACTOR;
    let grav_dt = GRAVITY * dt;
    let grid_max_z = origin.z + depth as f32 * voxel_size;
    let bedrock_top_y = origin.y + voxel_size;

    for i in 0..n {
        let st = state[i];
        if st == STATE_DEAD {
            continue;
        }
        if st == STATE_SLEEPING {
            res.sleeping_count += 1;
            continue;
        }
        if st != STATE_ACTIVE {
            continue;
        }

        let mut p = pos[i];
        let mut v = vel[i];
        let r = (half_r * scale[i]).clamp(0.05, voxel_size * 0.48);

        v.y -= grav_dt;
        let mut bounced = false;
        let mut hit_speed = 0.0f32;
        let mut supported_below = false;

        // Axis-separated X step against VoxelGrid + court walls.
        let next_x = p.x + v.x * dt;
        let gx_probe = ((next_x + v.x.signum() * r - origin.x) * inv_vs).floor() as i32;
        let gy_curr = ((p.y - origin.y) * inv_vs).floor() as i32;
        let gz_curr = ((p.z - origin.z) * inv_vs).floor() as i32;
        if next_x < court_min.x + r {
            p.x = court_min.x + r;
            hit_speed = hit_speed.max(v.x.abs());
            v.x = v.x.abs() * RESTITUTION;
            bounced = true;
        } else if next_x > court_max.x - r {
            p.x = court_max.x - r;
            hit_speed = hit_speed.max(v.x.abs());
            v.x = -v.x.abs() * RESTITUTION;
            bounced = true;
        } else if grid.is_solid(gx_probe, gy_curr, gz_curr) {
            hit_speed = hit_speed.max(v.x.abs());
            if v.x > 0.0 {
                p.x = origin.x + gx_probe as f32 * voxel_size - r - 0.002;
            } else {
                p.x = origin.x + (gx_probe + 1) as f32 * voxel_size + r + 0.002;
            }
            v.x = -v.x * RESTITUTION;
            v.z *= 0.85;
            spin[i] *= SPIN_DAMPING;
            bounced = true;
        } else {
            p.x = next_x;
        }

        // Axis-separated Z step against VoxelGrid + court walls.
        let next_z = p.z + v.z * dt;
        let gx_now = ((p.x - origin.x) * inv_vs).floor() as i32;
        let gz_probe = ((next_z + v.z.signum() * r - origin.z) * inv_vs).floor() as i32;
        if next_z < court_min.z + r {
            p.z = court_min.z + r;
            hit_speed = hit_speed.max(v.z.abs());
            v.z = v.z.abs() * RESTITUTION;
            bounced = true;
        } else if next_z > court_max.z - r {
            p.z = court_max.z - r;
            hit_speed = hit_speed.max(v.z.abs());
            v.z = -v.z.abs() * RESTITUTION;
            bounced = true;
        } else if grid.is_solid(gx_now, gy_curr, gz_probe) {
            hit_speed = hit_speed.max(v.z.abs());
            if v.z > 0.0 {
                p.z = origin.z + gz_probe as f32 * voxel_size - r - 0.002;
            } else {
                p.z = origin.z + (gz_probe + 1) as f32 * voxel_size + r + 0.002;
            }
            v.z = -v.z * RESTITUTION;
            v.x *= 0.85;
            spin[i] *= SPIN_DAMPING;
            bounced = true;
        } else {
            p.z = next_z;
        }

        // Axis-separated Y step against VoxelGrid + bedrock/apron floor + crater pile height.
        let next_y = p.y + v.y * dt;
        let gz_now = ((p.z - origin.z) * inv_vs).floor() as i32;
        let gy_probe = ((next_y + v.y.signum() * r - origin.y) * inv_vs).floor() as i32;

        let floor_limit = if p.z > grid_max_z {
            apron_ground_y + r
        } else {
            bedrock_top_y + r
        };

        let mut pile_cell_idx: i32 = -1;
        let mut pile_offset_y: f32 = 0.0;
        if gx_now >= 0
            && (gx_now as usize) < width
            && gz_now >= 0
            && (gz_now as usize) < depth
            && !pile_height.is_empty()
        {
            let col_idx = gx_now as usize + width * (gz_now as usize);
            if let Some(&cnt) = pile_height.get(col_idx) {
                pile_cell_idx = col_idx as i32;
                pile_offset_y = (cnt.min(MAX_PILE_PER_CELL) as f32) * pile_y_step;
            }
        }

        if next_y < floor_limit + pile_offset_y {
            p.y = floor_limit + pile_offset_y;
            hit_speed = hit_speed.max(v.y.abs());
            v.y = if v.y.abs() > 1.2 {
                v.y.abs() * RESTITUTION
            } else {
                0.0
            };
            v.x *= FLOOR_FRICTION;
            v.z *= FLOOR_FRICTION;
            spin[i] *= SPIN_DAMPING;
            supported_below = true;
            bounced = true;
        } else if next_y > court_max.y - r {
            p.y = court_max.y - r;
            v.y = -v.y.abs() * RESTITUTION;
        } else if v.y < 0.0 && grid.is_solid(gx_now, gy_probe, gz_now) {
            let top_y = origin.y + (gy_probe + 1) as f32 * voxel_size + r + pile_offset_y;
            p.y = top_y;
            hit_speed = hit_speed.max(v.y.abs());
            v.y = if v.y.abs() > 1.2 {
                v.y.abs() * RESTITUTION
            } else {
                0.0
            };
            v.x *= FLOOR_FRICTION;
            v.z *= FLOOR_FRICTION;
            spin[i] *= SPIN_DAMPING;
            supported_below = true;
            bounced = true;
        } else if v.y > 0.0 && grid.is_solid(gx_now, gy_probe, gz_now) {
            p.y = origin.y + gy_probe as f32 * voxel_size - r - 0.002;
            v.y = -v.y * RESTITUTION;
            bounced = true;
        } else {
            p.y = next_y;
        }

        if bounced && hit_speed > 2.2 && res.bounces.len() < 12 {
            res.bounces.push(RubbleBounceSample {
                pos: p,
                speed: hit_speed,
            });
        }

        let ang = angle[i] + spin[i] * dt;
        angle[i] = ang;

        if supported_below && v.length_squared() < SLEEP_SPEED_SQ {
            sleep_timer[i] += dt;
            if sleep_timer[i] >= SLEEP_TIME_REQ {
                state[i] = STATE_SLEEPING;
                vel[i] = Vector3::ZERO;
                spin[i] = 0.0;
                if pile_cell_idx >= 0 {
                    let c_idx = pile_cell_idx as usize;
                    if let Some(slot_h) = pile_height.get_mut(c_idx) {
                        *slot_h = slot_h.saturating_add(1).min(MAX_PILE_PER_CELL);
                    }
                    settled_cell[i] = pile_cell_idx;
                } else {
                    settled_cell[i] = -1;
                }
                let (jx, jz) = pile_jitter(i, voxel_size);
                p.x = (p.x + jx).clamp(court_min.x + r, court_max.x - r);
                p.z = (p.z + jz).clamp(court_min.z + r, court_max.z - r);
                pos[i] = p;
                let flat_basis = snap_to_flat_yaw_basis(axis[i], ang, scale[i]);
                write_instance_buffer(mm_buffer, i, flat_basis, p, color[i]);
                res.sleeping_count += 1;
                continue;
            }
        } else {
            sleep_timer[i] = 0.0;
        }

        pos[i] = p;
        vel[i] = v;

        let ax = if axis[i].length_squared() > 1e-4 {
            axis[i].normalized()
        } else {
            Vector3::UP
        };
        let basis = Basis::from_axis_angle(ax, ang) * scale[i];
        write_instance_buffer(mm_buffer, i, basis, p, color[i]);
        res.active_count += 1;
    }

    res
}
