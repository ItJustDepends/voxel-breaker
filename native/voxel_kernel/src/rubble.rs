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

#[cfg(test)]
mod tests {
    use super::*;

    const DT_60HZ: f32 = 1.0 / 60.0;
    const VOXEL_SIZE: f32 = 0.46875;
    const APRON_Y: f32 = 0.9375;

    struct RubbleTestWorld {
        w: usize,
        h: usize,
        d: usize,
        origin: Vector3,
        court_min: Vector3,
        court_max: Vector3,
        materials: Vec<u8>,
        pile_height: Vec<u8>,
        pos: Vec<Vector3>,
        vel: Vec<Vector3>,
        axis: Vec<Vector3>,
        angle: Vec<f32>,
        spin: Vec<f32>,
        scale: Vec<f32>,
        color: Vec<Color>,
        sleep_timer: Vec<f32>,
        state: Vec<u8>,
        settled_cell: Vec<i32>,
        mm_buffer: Vec<f32>,
        cursor: usize,
    }

    impl RubbleTestWorld {
        fn new(capacity: usize) -> Self {
            let (w, h, d) = (32, 24, 32);
            let origin = Vector3::new(-7.5, 0.0, -18.0);
            let court_min = origin;
            let court_max = Vector3::new(7.5, 16.0, 6.0);
            let mut materials = vec![0u8; w * h * d];
            let stride_z = w * h;
            for z in 0..d {
                for x in 0..w {
                    materials[x + stride_z * z] = 1; // y = 0 bedrock
                }
            }
            Self {
                w,
                h,
                d,
                origin,
                court_min,
                court_max,
                materials,
                pile_height: vec![0u8; w * d],
                pos: vec![Vector3::ZERO; capacity],
                vel: vec![Vector3::ZERO; capacity],
                axis: vec![Vector3::UP; capacity],
                angle: vec![0.0; capacity],
                spin: vec![0.0; capacity],
                scale: vec![1.0; capacity],
                color: vec![Color::WHITE; capacity],
                sleep_timer: vec![0.0; capacity],
                state: vec![STATE_DEAD; capacity],
                settled_cell: vec![-1; capacity],
                mm_buffer: vec![0.0; capacity * 16],
                cursor: 0,
            }
        }

        fn idx(&self, x: usize, y: usize, z: usize) -> usize {
            x + self.w * y + (self.w * self.h) * z
        }

        fn cell_center(&self, x: usize, y: usize, z: usize) -> Vector3 {
            self.origin
                + Vector3::new(x as f32 + 0.5, y as f32 + 0.5, z as f32 + 0.5) * VOXEL_SIZE
        }

        fn spawn_slot(
            &mut self,
            pos: Vector3,
            vel: Vector3,
            axis: Vector3,
            spin: f32,
            scale: f32,
            color: Color,
        ) -> usize {
            let cap = self.state.len();
            let slot = self.cursor % cap;
            self.cursor = self.cursor.wrapping_add(1);
            if self.state[slot] == STATE_SLEEPING && self.settled_cell[slot] >= 0 {
                let c_idx = self.settled_cell[slot] as usize;
                if let Some(h) = self.pile_height.get_mut(c_idx) {
                    *h = h.saturating_sub(1);
                }
            }
            self.pos[slot] = pos;
            self.vel[slot] = vel;
            self.axis[slot] = axis;
            self.angle[slot] = 0.0;
            self.spin[slot] = spin;
            self.scale[slot] = scale;
            self.color[slot] = color;
            self.sleep_timer[slot] = 0.0;
            self.state[slot] = STATE_ACTIVE;
            self.settled_cell[slot] = -1;
            slot
        }

        fn wake_in_sphere(&mut self, center: Vector3, radius: f32, kick_speed: f32) -> usize {
            let r_sq = radius * radius;
            let mut woken = 0usize;
            for i in 0..self.state.len() {
                if self.state[i] != STATE_SLEEPING {
                    continue;
                }
                let delta = self.pos[i] - center;
                if delta.length_squared() > r_sq {
                    continue;
                }
                if self.settled_cell[i] >= 0 {
                    let c_idx = self.settled_cell[i] as usize;
                    if let Some(h) = self.pile_height.get_mut(c_idx) {
                        *h = h.saturating_sub(1);
                    }
                    self.settled_cell[i] = -1;
                }
                let dir = if delta.length_squared() > 1e-6 {
                    delta.normalized()
                } else {
                    Vector3::UP
                };
                self.state[i] = STATE_ACTIVE;
                self.sleep_timer[i] = 0.0;
                self.vel[i] = Vector3::new(dir.x * kick_speed, kick_speed * 0.65, dir.z * kick_speed);
                self.spin[i] = 6.0;
                woken += 1;
            }
            woken
        }

        fn step(&mut self, dt: f32) -> RubbleStepResult {
            let count = self.state.len();
            step_rubble_batch(
                count,
                dt,
                self.w,
                self.h,
                self.d,
                self.origin,
                VOXEL_SIZE,
                self.court_min,
                self.court_max,
                APRON_Y,
                &self.materials,
                &mut self.pile_height,
                &mut self.pos,
                &mut self.vel,
                &self.axis,
                &mut self.angle,
                &mut self.spin,
                &self.scale,
                &self.color,
                &mut self.sleep_timer,
                &mut self.state,
                &mut self.settled_cell,
                &mut self.mm_buffer,
            )
        }
    }

    #[test]
    fn spawn_burst_integrates_gravity_and_packs_multimesh_buffer() {
        let mut world = RubbleTestWorld::new(24);
        let center = world.cell_center(16, 12, 16);
        let shard_col = Color::from_rgba(0.75, 0.35, 0.2, 1.0);

        for i in 0..24 {
            let ang = (i as f32) * (std::f32::consts::TAU / 24.0);
            let vel = Vector3::new(ang.cos() * 4.0, 2.5, ang.sin() * 4.0);
            let axis = Vector3::new(1.0, 0.5, -0.25);
            world.spawn_slot(center, vel, axis, 5.0, 0.9, shard_col);
        }

        let start_y = world.pos[0].y;
        let start_vy = world.vel[0].y;
        let res = world.step(DT_60HZ);

        assert_eq!(res.active_count, 24);
        assert_eq!(res.sleeping_count, 0);

        let expected_vy = start_vy - GRAVITY * DT_60HZ;
        let expected_y = start_y + expected_vy * DT_60HZ;
        assert!((world.vel[0].y - expected_vy).abs() < 1e-4);
        assert!((world.pos[0].y - expected_y).abs() < 1e-4);

        for i in 0..24 {
            let base = i * 16;
            for f in &world.mm_buffer[base..base + 16] {
                assert!(f.is_finite(), "mm_buffer contains non-finite float at slot {i}");
            }
            assert!((world.mm_buffer[base + 3] - world.pos[i].x).abs() < 1e-5);
            assert!((world.mm_buffer[base + 7] - world.pos[i].y).abs() < 1e-5);
            assert!((world.mm_buffer[base + 11] - world.pos[i].z).abs() < 1e-5);
            assert!((world.mm_buffer[base + 12] - shard_col.r).abs() < 1e-5);
            assert!((world.mm_buffer[base + 13] - shard_col.g).abs() < 1e-5);
            assert!((world.mm_buffer[base + 14] - shard_col.b).abs() < 1e-5);
            assert!((world.mm_buffer[base + 15] - shard_col.a).abs() < 1e-5);
        }
    }

    #[test]
    fn voxel_grid_wall_and_ground_collision_damps_velocity_and_caps_bounces() {
        let mut world = RubbleTestWorld::new(24);
        // Solid masonry wall along X = 18, Y = 1..10, Z = 10..22.
        for z in 10..22 {
            for y in 1..10 {
                let idx = world.idx(18, y, z);
                world.materials[idx] = 2;
            }
        }
        // Solid voxel shelf at (10, 4, 16).
        let shelf_idx = world.idx(10, 4, 16);
        world.materials[shelf_idx] = 2;

        // Slot 0: fire +X directly into the voxel wall at x = 18.
        let wall_start = world.cell_center(17, 5, 16);
        let init_spin = 8.0f32;
        world.spawn_slot(
            wall_start,
            Vector3::new(14.0, 0.0, 3.0),
            Vector3::UP,
            init_spin,
            1.0,
            Color::WHITE,
        );

        // Slot 1: drop downward onto the solid voxel shelf at (10, 4, 16).
        let shelf_drop = world.cell_center(10, 5, 16);
        world.spawn_slot(
            shelf_drop,
            Vector3::new(4.0, -12.0, -2.0),
            Vector3::UP,
            6.0,
            1.0,
            Color::WHITE,
        );

        // Slots 2..22: 20 high-speed shards slamming the apron floor (p.z > grid_max_z = -3.0)
        // to verify bounce audio sample cap <= 12.
        for k in 0..20 {
            world.spawn_slot(
                Vector3::new(-4.0 + k as f32 * 0.4, APRON_Y + 0.25, 1.0),
                Vector3::new(0.0, -14.0, 0.0),
                Vector3::UP,
                4.0,
                1.0,
                Color::WHITE,
            );
        }

        let res = world.step(DT_60HZ);

        // Slot 0 reflected -X with RESTITUTION and damped spin & tangential Z velocity.
        assert!(world.vel[0].x < 0.0, "shard must bounce off +X voxel wall");
        assert!(
            (world.vel[0].x - (-14.0 * RESTITUTION)).abs() < 1e-3,
            "expected damped rebound {}, got {}",
            -14.0 * RESTITUTION,
            world.vel[0].x
        );
        assert!((world.vel[0].z - 3.0 * 0.85).abs() < 1e-3);
        assert!((world.spin[0] - init_spin * SPIN_DAMPING).abs() < 1e-3);

        // Slot 1 bounced upward off the voxel shelf with FLOOR_FRICTION on X/Z.
        assert!(world.vel[1].y > 0.0, "shard must rebound off solid voxel top");
        assert!((world.vel[1].x - 4.0 * FLOOR_FRICTION).abs() < 1e-3);
        assert!((world.vel[1].z - (-2.0 * FLOOR_FRICTION)).abs() < 1e-3);

        // Apron shards stayed >= apron_ground_y + r and bounce samples capped at <= 12.
        assert!(world.pos[2].y >= APRON_Y + 0.05);
        assert!(
            res.bounces.len() <= 12 && !res.bounces.is_empty(),
            "bounce sample list must be non-empty and capped at 12 (got {})",
            res.bounces.len()
        );
    }

    #[test]
    fn shards_settle_into_sleep_and_cap_crater_pile_height() {
        let mut world = RubbleTestWorld::new(10);
        let drop_pos = world.cell_center(12, 2, 12);
        for _ in 0..10 {
            world.spawn_slot(drop_pos, Vector3::new(0.0, -0.5, 0.0), Vector3::UP, 1.0, 1.0, Color::WHITE);
        }

        let mut last = RubbleStepResult::default();
        for _ in 0..90 {
            last = world.step(DT_60HZ);
            if last.sleeping_count == 10 {
                break;
            }
        }

        assert_eq!(last.sleeping_count, 10, "all 10 shards must settle to sleep");
        assert_eq!(last.active_count, 0);
        let col_idx = 12 + world.w * 12;
        assert_eq!(
            world.pile_height[col_idx], MAX_PILE_PER_CELL,
            "pile height must clamp at MAX_PILE_PER_CELL ({MAX_PILE_PER_CELL})"
        );
        for i in 0..10 {
            assert_eq!(world.state[i], STATE_SLEEPING);
            assert_eq!(world.vel[i], Vector3::ZERO);
            assert_eq!(world.spin[i], 0.0);
            assert_eq!(world.settled_cell[i], col_idx as i32);
            // Flat yaw basis puts (0, scale, 0) in row 1.
            let base = i * 16;
            assert!((world.mm_buffer[base + 4]).abs() < 1e-5);
            assert!((world.mm_buffer[base + 5] - 1.0).abs() < 1e-5);
            assert!((world.mm_buffer[base + 6]).abs() < 1e-5);
        }
    }

    #[test]
    fn wake_in_sphere_reactivates_sleeping_shards_over_carved_cavity() {
        let mut world = RubbleTestWorld::new(4);
        // Build a 3x3 shelf at y = 5 around (16, 5, 16) and a separate control shelf at (4, 5, 4).
        for dz in 15..=17 {
            for dx in 15..=17 {
                let i = world.idx(dx, 5, dz);
                world.materials[i] = 2;
            }
        }
        let ctrl_idx = world.idx(4, 5, 4);
        world.materials[ctrl_idx] = 2;

        // Spawn 2 shards on the main shelf and 1 control shard far away.
        let shelf_top = world.cell_center(16, 6, 16);
        let ctrl_top = world.cell_center(4, 6, 4);
        world.spawn_slot(shelf_top, Vector3::new(0.0, -0.2, 0.0), Vector3::UP, 0.5, 1.0, Color::WHITE);
        world.spawn_slot(shelf_top, Vector3::new(0.0, -0.2, 0.0), Vector3::UP, 0.5, 1.0, Color::WHITE);
        world.spawn_slot(ctrl_top, Vector3::new(0.0, -0.2, 0.0), Vector3::UP, 0.5, 1.0, Color::WHITE);

        for _ in 0..90 {
            let res = world.step(DT_60HZ);
            if res.sleeping_count == 3 {
                break;
            }
        }
        assert_eq!(world.state[0], STATE_SLEEPING);
        assert_eq!(world.state[1], STATE_SLEEPING);
        assert_eq!(world.state[2], STATE_SLEEPING);
        let settled_y_on_shelf = world.pos[0].y;

        // Carve away the main shelf and wake sleeping shards in a 2.5u sphere.
        for dz in 15..=17 {
            for dx in 15..=17 {
                let i = world.idx(dx, 5, dz);
                world.materials[i] = 0;
            }
        }
        let woken = world.wake_in_sphere(world.cell_center(16, 5, 16), 2.5, 1.5);
        assert_eq!(woken, 2, "only the 2 shards inside wake sphere should reactivate");
        assert_eq!(world.state[0], STATE_ACTIVE);
        assert_eq!(world.state[1], STATE_ACTIVE);
        assert_eq!(world.state[2], STATE_SLEEPING, "distant shard must stay asleep");

        // Step until the woken shards fall through the cavity and re-settle on bedrock below.
        for _ in 0..120 {
            let _ = world.step(DT_60HZ);
        }
        assert!(
            world.pos[0].y < settled_y_on_shelf - 1.5,
            "woken shard must drop onto lower floor (was {settled_y_on_shelf}, now {})",
            world.pos[0].y
        );
        assert_eq!(world.state[2], STATE_SLEEPING);
    }

    #[test]
    fn ring_buffer_overwrite_cap_maintains_bounded_pool_without_oob() {
        const CAP: usize = 16;
        let mut world = RubbleTestWorld::new(CAP);
        let center = world.cell_center(16, 3, 16);

        for wave in 0..5 {
            for k in 0..8 {
                let vx = ((k as f32) - 3.5) * 1.2;
                let vz = ((wave as f32) - 2.0) * 1.1;
                world.spawn_slot(center, Vector3::new(vx, 3.0, vz), Vector3::UP, 4.0, 0.85, Color::WHITE);
            }
            for _ in 0..20 {
                let res = world.step(DT_60HZ);
                assert!(
                    res.active_count + res.sleeping_count <= CAP,
                    "pool exceeded ring-buffer cap {CAP}: active={}, sleeping={}",
                    res.active_count,
                    res.sleeping_count
                );
            }
        }

        assert!(world.pile_height.iter().all(|&h| h <= MAX_PILE_PER_CELL));
        assert!(world.mm_buffer.iter().all(|f| f.is_finite()));
    }

    #[test]
    fn edge_cases_zero_axis_out_of_bounds_and_short_slices_produce_zero_nan() {
        let mut world = RubbleTestWorld::new(4);

        // Zero-length spin axis + out-of-bounds starting position + zero/huge scale + unknown state.
        world.spawn_slot(
            Vector3::new(-500.0, 500.0, -500.0),
            Vector3::new(-40.0, 20.0, -40.0),
            Vector3::ZERO,
            10.0,
            0.0,
            Color::WHITE,
        );
        world.spawn_slot(
            Vector3::new(500.0, -100.0, 500.0),
            Vector3::new(40.0, -20.0, 40.0),
            Vector3::ZERO,
            -10.0,
            999.0,
            Color::WHITE,
        );
        world.state[2] = 99; // invalid state byte must be ignored safely

        // Zero / negative dt and tiny voxel_size early-exit cleanly.
        let r0 = world.step(0.0);
        assert_eq!(r0.active_count, 0);
        let r_neg = world.step(-0.05);
        assert_eq!(r_neg.active_count, 0);

        // Normal step clamps out-of-bounds positions into court and produces zero NaN/Inf.
        let r_ok = world.step(DT_60HZ);
        assert_eq!(r_ok.active_count, 2);
        for i in 0..2 {
            assert!(world.pos[i].x.is_finite() && world.pos[i].y.is_finite() && world.pos[i].z.is_finite());
            assert!(world.vel[i].x.is_finite() && world.vel[i].y.is_finite() && world.vel[i].z.is_finite());
            assert!(world.pos[i].x >= world.court_min.x && world.pos[i].x <= world.court_max.x);
            assert!(world.pos[i].z >= world.court_min.z && world.pos[i].z <= world.court_max.z);
        }
        assert!(world.mm_buffer.iter().all(|f| f.is_finite()));

        // Short mm_buffer (only room for 1 instance) and empty pile_height must never panic.
        let mut short_mm = vec![0.0f32; 16];
        let mut empty_pile: Vec<u8> = Vec::new();
        let r_short = step_rubble_batch(
            4,
            DT_60HZ,
            world.w,
            world.h,
            world.d,
            world.origin,
            VOXEL_SIZE,
            world.court_min,
            world.court_max,
            APRON_Y,
            &world.materials,
            &mut empty_pile,
            &mut world.pos,
            &mut world.vel,
            &world.axis,
            &mut world.angle,
            &mut world.spin,
            &world.scale,
            &world.color,
            &mut world.sleep_timer,
            &mut world.state,
            &mut world.settled_cell,
            &mut short_mm,
        );
        assert_eq!(r_short.active_count, 1);
        assert!(short_mm.iter().all(|f| f.is_finite()));
    }
}
