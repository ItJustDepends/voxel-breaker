//! Batched 120 Hz multi-ball swept-sphere voxel DDA physics kernel.
//!
//! Physics rules:
//! - Outbound (`vel.z <= 0`): zero-gravity linear flight with min-Vz guard.
//! - Returning (`vel.z > 0`): Frost Cryo-Brake (`dt_eff = dt * 0.82`) scaling both
//!   displacement and gravity identically, apex-bounded Newtonian return corridor,
//!   and calibrated 1-hop forecourt bounce (`[2.35, 3.25]` apex; 2nd bounce misses).
//! - Mid-corridor Split Gate swept AABB detection (`HIT_SPLIT_GATE`).
//! - Ghost-edge normal suppression and leading-face-deduplicated 3D Amanatides & Woo DDA.

use godot::builtin::{Vector3, Vector3i};

pub const HIT_NONE: i32 = 0;
pub const HIT_WALL: i32 = 1;
pub const HIT_VOXEL: i32 = 2;
pub const HIT_MISS: i32 = 3;
pub const HIT_FORECOURT_HOP: i32 = 4;
pub const HIT_SPLIT_GATE: i32 = 5;
pub const HIT_LIGHTNING_FLYBY: i32 = 6;
pub const HIT_RESONANCE_SHATTER: i32 = 7;
pub const HIT_SPEED_DEFLECT: i32 = 8;
pub const HIT_RESONANCE_CHIME: i32 = 9;

pub const FLYBY_COOLDOWN_SLOTS: usize = 64;
const LIGHTNING_FLYBY_RADIUS: f32 = 1.85;
const LIGHTNING_FLYBY_COOLDOWN: f32 = 0.09;
const MAGNUS_ACCEL_COEFF: f32 = 0.032;
const MAX_BALL_SPIN_Y: f32 = 25.0;
const SPEED_ARMOR_MIN_SPEED: f32 = 34.0;
const RESONANCE_CRYSTAL_MAX_SPEED: f32 = 22.0;

const MAX_SUB_BOUNCES: usize = 4;
const SIN_MIN_VZ_ANGLE: f32 = 0.258_819_04; // sin(15 deg)
const SURFACE_EPSILON: f32 = 0.001;
const LONG_SWEEP_CELL_THRESHOLD: i32 = 256;

const FORECOURT_HOP_APEX_MIN: f32 = 2.35;
const FORECOURT_HOP_APEX_MAX: f32 = 3.25;
const RETURN_TARGET_Y_MIN: f32 = 1.55;
const RETURN_TARGET_Y_MAX: f32 = 2.95;
const MAX_BALL_SPEED: f32 = 42.0;
const BUMPER_SPEED_MULT: f32 = 1.25;
const BUMPER_RETURN_BOOST_MULT: f32 = 1.15;
const FROST_CRYO_BRAKE_MULT: f32 = 0.82;
const HUMAN_REACT_BUDGET: f32 = 0.22;
const MIN_RETURN_VZ: f32 = 4.0;

const BIT_ACTIVE: i32 = 1;
const BIT_METEOR: i32 = 2;
const SPLIT_GEN_SHIFT: i32 = 4;
const SPLIT_GEN_MASK: i32 = 0xF0;

const ELEM_FROST: i32 = 2;
const ELEM_LIGHTNING: i32 = 3;
#[allow(dead_code)]
pub const ELEM_POISON: i32 = 4;

const KIND_INDESTRUCTIBLE: u8 = 5;
const KIND_VAULT_GATE: u8 = 9;
const KIND_BUMPER: u8 = 13;
const KIND_MAGMA_SLAG: u8 = 15;
const KIND_SPEED_ARMOR: u8 = 16;
const KIND_RESONANCE_CRYSTAL: u8 = 17;
const FLAG_SHIELDED: u8 = 8;

/// World and tempo parameters unpacked once per physics tick.
pub struct BatchWorldConfig {
    pub grid_w: i32,
    pub grid_h: i32,
    pub grid_d: i32,
    pub active_min: Vector3i,
    pub active_max: Vector3i,
    pub voxel_size: f32,
    pub origin: Vector3,
    pub apron_y: f32,
    pub court_min: Vector3,
    pub court_max: Vector3,
    pub player_pos: Vector3,
    pub return_speed_min: f32,
    pub return_speed_max: f32,
    pub return_gravity: f32,
    pub max_return_yaw_deg: f32,
    pub run_speed: f32,
    pub dash_speed: f32,
    pub forecourt_z: f32,
    pub player_min_x: f32,
    pub player_max_x: f32,
    pub player_min_z: f32,
    pub player_max_z: f32,
}

/// Flat hit event arrays returned across FFI.
#[derive(Default)]
pub struct BallBatchHits {
    pub hit_ball_idx: Vec<i32>,
    pub hit_type: Vec<i32>,
    pub hit_cell_idx: Vec<i32>,
    pub hit_pos: Vec<Vector3>,
    pub hit_normal: Vec<Vector3>,
    pub hit_extra_i32: Vec<i32>,
}

/// Read-only grid layout and voxel slices cached once per batch tick.
struct GridSweepContext<'a> {
    gw: i32,
    gh: i32,
    gd: i32,
    gw_u: usize,
    stride_z: usize,
    vs: f32,
    inv_vs: f32,
    half_vs: f32,
    orig: Vector3,
    grid_max_z: f32,
    act_min: Vector3i,
    act_max: Vector3i,
    materials: &'a [u8],
    mat_kind: &'a [u8],
    flags_grid: &'a [u8],
}

/// Per-ball mutable kinematic state unpacked from SoA slices for one tick.
struct BallKinematics {
    pos: Vector3,
    vel: Vector3,
    speed: f32,
    radius: f32,
    ret_grav: f32,
    spin_y: f32,
    bits: i32,
    element: i32,
    pierce: i32,
    forecourt_bounces: i32,
    any_bounce: bool,
    last_pierced_cell: i32,
}

/// Precomputed swept-sphere ray segment parameters for one sub-step.
struct RaySweep {
    start: Vector3,
    disp: Vector3,
    abs_d: Vector3,
    inv_d: Vector3,
    disp_len_sq: f32,
    radius: f32,
}

impl RaySweep {
    #[inline]
    fn new(start: Vector3, disp: Vector3, disp_len_sq: f32, radius: f32) -> Self {
        let abs_d = Vector3::new(disp.x.abs(), disp.y.abs(), disp.z.abs());
        let inv_d = Vector3::new(
            if abs_d.x >= 1e-8 { 1.0 / disp.x } else { 0.0 },
            if abs_d.y >= 1e-8 { 1.0 / disp.y } else { 0.0 },
            if abs_d.z >= 1e-8 { 1.0 / disp.z } else { 0.0 },
        );
        Self {
            start,
            disp,
            abs_d,
            inv_d,
            disp_len_sq,
            radius,
        }
    }
}

/// Hoisted Z/Y slab intersection bounds shared across an X row of voxels.
struct SlabYZ {
    tyz_enter: f32,
    tyz_exit: f32,
    nyz_axis: i32,
    nyz_sign: f32,
    vy_min: f32,
    vy_max: f32,
    vz_min: f32,
    vz_max: f32,
}

/// Earliest collision candidate accumulated across walls and voxels for one sub-step.
struct VoxelSweepCandidate {
    best_t: f32,
    best_type: i32,
    best_nx: f32,
    best_ny: f32,
    best_nz: f32,
    best_cx: i32,
    best_cy: i32,
    best_cz: i32,
    best_center_dist_sq: f32,
}

impl VoxelSweepCandidate {
    #[inline]
    fn none() -> Self {
        Self {
            best_t: 2.0,
            best_type: HIT_NONE,
            best_nx: 0.0,
            best_ny: 0.0,
            best_nz: 0.0,
            best_cx: 0,
            best_cy: 0,
            best_cz: 0,
            best_center_dist_sq: f32::INFINITY,
        }
    }
}

/// Appends one hit event to the flat SoA hit buffers.
#[inline]
fn emit_hit(
    hits: &mut BallBatchHits,
    ball_idx: usize,
    hit_type: i32,
    cell_idx: i32,
    pos: Vector3,
    normal: Vector3,
    extra: i32,
) {
    hits.hit_ball_idx.push(ball_idx as i32);
    hits.hit_type.push(hit_type);
    hits.hit_cell_idx.push(cell_idx);
    hits.hit_pos.push(pos);
    hits.hit_normal.push(normal);
    hits.hit_extra_i32.push(extra);
}

#[inline]
fn enforce_speed_and_min_vz(vel: Vector3, target_speed: f32) -> Vector3 {
    let speed = if target_speed > 0.0 {
        target_speed
    } else {
        vel.length()
    };
    if speed <= 1e-6 {
        return Vector3::ZERO;
    }
    let mut v = vel;
    let len_sq = v.length_squared();
    let target_sq = speed * speed;
    if len_sq <= 1e-8 {
        v = Vector3::new(0.0, 0.0, -speed);
    } else if (len_sq - target_sq).abs() > 1e-4 * target_sq {
        v *= speed / len_sq.sqrt();
    }

    let min_vz = SIN_MIN_VZ_ANGLE * speed;
    if v.z.abs() < min_vz {
        let z_sign = if v.z < 0.0 { -1.0 } else { 1.0 };
        let new_vz = z_sign * min_vz;
        let target_xy = (target_sq - new_vz * new_vz).max(0.0).sqrt();
        let xy_len_sq = v.x * v.x + v.y * v.y;
        if xy_len_sq > 1e-8 {
            let xy_scale = target_xy / xy_len_sq.sqrt();
            v = Vector3::new(v.x * xy_scale, v.y * xy_scale, new_vz);
        } else {
            v = Vector3::new(target_xy, 0.0, new_vz);
        }
    }
    v
}

#[inline]
fn reflect_vec(v: Vector3, n: Vector3) -> Vector3 {
    v - n * (2.0 * v.dot(n))
}

/// Calibrates a returning (`+Z`) ball onto an apex-bounded Newtonian parabola landing
/// in `[1.55, 2.95]` at the player's strike plane without clipping the court ceiling.
fn calibrate_return_velocity(
    pos: Vector3,
    vel: &mut Vector3,
    speed: &mut f32,
    return_gravity: &mut f32,
    radius: f32,
    cfg: &BatchWorldConfig,
    speed_boost_mult: f32,
) {
    let raw_vel = *vel;
    let raw_spd = (*speed).max(raw_vel.length());
    let boost = speed_boost_mult.max(1.0);
    let min_spd = cfg.return_speed_min;
    let max_spd = (cfg.return_speed_max * boost).min(MAX_BALL_SPEED);
    let target_horiz_spd = (raw_spd * 0.78 * boost).clamp(min_spd, max_spd);

    let max_yaw_rad = cfg.max_return_yaw_deg.to_radians();
    let raw_yaw = raw_vel.x.atan2(raw_vel.z.max(0.5));
    let clamped_yaw = raw_yaw.clamp(-max_yaw_rad, max_yaw_rad);

    let vz = (clamped_yaw.cos() * target_horiz_spd).max(MIN_RETURN_VZ);
    let mut vx = clamped_yaw.sin() * target_horiz_spd;

    let z_player_strike =
        (cfg.player_pos.z - 0.85).clamp(cfg.player_min_z + 1.0, cfg.player_max_z - 1.0);
    let z_target = (pos.z + 2.5).max(z_player_strike);
    let dz = z_target - pos.z;
    let t_flight = (dz / vz.max(MIN_RETURN_VZ)).max(0.14);

    let safe_x_min = cfg.player_min_x + 1.1;
    let safe_x_max = cfg.player_max_x - 1.1;
    let pred_x = pos.x + vx * t_flight;
    if pred_x < safe_x_min || pred_x > safe_x_max {
        let clamped_x = pred_x.clamp(safe_x_min, safe_x_max);
        let desired_vx = (clamped_x - pos.x) / t_flight;
        vx += (desired_vx - vx) * 0.80;
    }

    let avail_t = (t_flight - HUMAN_REACT_BUDGET).max(0.10);
    let max_human_x =
        avail_t * cfg.run_speed + (cfg.dash_speed - cfg.run_speed) * avail_t.min(0.16) + 2.35;
    let final_pred_x = pos.x + vx * t_flight;
    let dx_from_player = final_pred_x - cfg.player_pos.x;
    if dx_from_player.abs() > max_human_x {
        let sign_dx = if dx_from_player >= 0.0 { 1.0 } else { -1.0 };
        let goal_x = (cfg.player_pos.x + sign_dx * max_human_x * 0.90).clamp(safe_x_min, safe_x_max);
        vx = (goal_x - pos.x) / t_flight;
    }

    let y_bias = ((pos.y - cfg.apron_y) / (cfg.court_max.y - cfg.apron_y).max(1.0)).clamp(0.0, 1.0);
    let y_target = (RETURN_TARGET_Y_MIN + y_bias * (RETURN_TARGET_Y_MAX - RETURN_TARGET_Y_MIN))
        .clamp(RETURN_TARGET_Y_MIN, RETURN_TARGET_Y_MAX);

    let mut g_eff = cfg.return_gravity.max(1.0);
    let mut vy_star = (y_target - pos.y + 0.5 * g_eff * t_flight * t_flight) / t_flight;

    let h_cap = (cfg.court_max.y - radius - 1.2).min((pos.y + 2.0).max(14.0));
    if pos.y >= h_cap - 0.25 {
        // Already near the court ceiling: arc purely downward into y_target with zero roof clip.
        g_eff = ((2.0 * (pos.y - y_target).max(0.5)) / (t_flight * t_flight)).max(1.0);
        vy_star = 0.0;
    } else if vy_star > 0.0 {
        let t_apex = vy_star / g_eff;
        if t_apex < t_flight {
            let y_apex = pos.y + 0.5 * vy_star * t_apex;
            if y_apex > h_cap {
                let a = (h_cap - pos.y).max(0.15).sqrt();
                let b = (h_cap - y_target).max(0.15).sqrt();
                g_eff = (2.0 * (a + b) * (a + b)) / (t_flight * t_flight);
                vy_star = a * (2.0 * g_eff).sqrt();
            }
        }
    }

    *return_gravity = g_eff;
    *vel = Vector3::new(vx, vy_star, vz);
    *speed = vel.length();
}

#[inline]
fn segment_aabb_enter_t(start: Vector3, disp: Vector3, bmin: Vector3, bmax: Vector3) -> Option<f32> {
    let mut t_min = 0.0f32;
    let mut t_max = 1.0f32;

    let axes = [
        (start.x, disp.x, bmin.x, bmax.x),
        (start.y, disp.y, bmin.y, bmax.y),
        (start.z, disp.z, bmin.z, bmax.z),
    ];
    for (s, d, lo, hi) in axes {
        if d.abs() < 1e-8 {
            if s < lo || s > hi {
                return None;
            }
        } else {
            let inv = 1.0 / d;
            let mut t1 = (lo - s) * inv;
            let mut t2 = (hi - s) * inv;
            if t1 > t2 {
                core::mem::swap(&mut t1, &mut t2);
            }
            if t1 > t_min {
                t_min = t1;
            }
            if t2 < t_max {
                t_max = t2;
            }
            if t_min > t_max {
                return None;
            }
        }
    }
    if t_max >= 0.0 && t_min <= 1.0 {
        Some(t_min.clamp(0.0, 1.0))
    } else {
        None
    }
}

/// Tests an outbound ball segment against all active Mid-Corridor Split Gates.
/// Triggers at most once per outbound flight (`split_gen == 0`).
fn test_split_gate_crossing(
    ball_idx: usize,
    ball: &mut BallKinematics,
    disp: Vector3,
    split_gates: &[f32],
    hits: &mut BallBatchHits,
) {
    let n_gates = split_gates.len() / 8;
    let split_gen = (ball.bits & SPLIT_GEN_MASK) >> SPLIT_GEN_SHIFT;
    if n_gates == 0 || ball.vel.z >= 0.0 || split_gen != 0 {
        return;
    }

    let r = ball.radius;
    for g in 0..n_gates {
        let gb = g * 8;
        let g_cx = split_gates[gb];
        let g_cy = split_gates[gb + 1];
        let g_cz = split_gates[gb + 2];
        let g_hx = split_gates[gb + 3] + r;
        let g_hy = split_gates[gb + 4] + r;
        let g_hz = split_gates[gb + 5] + r;
        let gate_id = split_gates[gb + 7] as i32;
        let bmin = Vector3::new(g_cx - g_hx, g_cy - g_hy, g_cz - g_hz);
        let bmax = Vector3::new(g_cx + g_hx, g_cy + g_hy, g_cz + g_hz);
        if let Some(t_gate) = segment_aabb_enter_t(ball.pos, disp, bmin, bmax) {
            ball.bits = (ball.bits & !SPLIT_GEN_MASK) | (1 << SPLIT_GEN_SHIFT);
            let gate_pos = ball.pos + disp * t_gate;
            emit_hit(
                hits,
                ball_idx,
                HIT_SPLIT_GATE,
                -1,
                gate_pos,
                Vector3::BACK,
                gate_id,
            );
            break;
        }
    }
}

#[inline]
fn test_court_plane(
    cand: &mut VoxelSweepCandidate,
    t_raw: f32,
    clamped_inside: bool,
    hit_type: i32,
    normal: Vector3,
) {
    let tw = if t_raw <= 0.0 && clamped_inside {
        0.0
    } else {
        t_raw
    };
    if (0.0..=1.0).contains(&tw) && tw < cand.best_t {
        cand.best_t = tw;
        cand.best_type = hit_type;
        cand.best_nx = normal.x;
        cand.best_ny = normal.y;
        cand.best_nz = normal.z;
    }
}

/// Sweeps the ball against court walls, apron/grid floor planes, and backline miss plane.
fn sweep_court_walls(
    cfg: &BatchWorldConfig,
    grid: &GridSweepContext<'_>,
    ray: &RaySweep,
    cand: &mut VoxelSweepCandidate,
) {
    let cmin = cfg.court_min;
    let cmax = cfg.court_max;
    let r = ray.radius;
    let s = ray.start;
    let d = ray.disp;

    if d.x < -1e-8 {
        let limit = cmin.x + r;
        test_court_plane(
            cand,
            (limit - s.x) / d.x,
            s.x <= limit + SURFACE_EPSILON,
            HIT_WALL,
            Vector3::new(1.0, 0.0, 0.0),
        );
    }
    if d.x > 1e-8 {
        let limit = cmax.x - r;
        test_court_plane(
            cand,
            (limit - s.x) / d.x,
            s.x >= limit - SURFACE_EPSILON,
            HIT_WALL,
            Vector3::new(-1.0, 0.0, 0.0),
        );
    }
    if d.y < -1e-8 {
        let apron_limit = cfg.apron_y + r;
        let mut t_apron = (apron_limit - s.y) / d.y;
        if t_apron <= 0.0 && s.y <= apron_limit + SURFACE_EPSILON && s.z > grid.grid_max_z - r {
            t_apron = 0.0;
        }
        if (0.0..=1.0).contains(&t_apron) && t_apron < cand.best_t {
            let hit_z_apron = s.z + d.z * t_apron;
            if hit_z_apron > grid.grid_max_z - r {
                cand.best_t = t_apron;
                cand.best_type = HIT_WALL;
                cand.best_nx = 0.0;
                cand.best_ny = 1.0;
                cand.best_nz = 0.0;
            }
        }

        let floor_limit = cmin.y + r;
        test_court_plane(
            cand,
            (floor_limit - s.y) / d.y,
            s.y <= floor_limit + SURFACE_EPSILON,
            HIT_WALL,
            Vector3::new(0.0, 1.0, 0.0),
        );
    }
    if d.y > 1e-8 {
        let limit = cmax.y - r;
        test_court_plane(
            cand,
            (limit - s.y) / d.y,
            s.y >= limit - SURFACE_EPSILON,
            HIT_WALL,
            Vector3::new(0.0, -1.0, 0.0),
        );
    }
    if d.z < -1e-8 {
        let limit = cmin.z + r;
        test_court_plane(
            cand,
            (limit - s.z) / d.z,
            s.z <= limit + SURFACE_EPSILON,
            HIT_WALL,
            Vector3::new(0.0, 0.0, 1.0),
        );
    }
    if d.z > 1e-8 {
        let limit = cmax.z;
        test_court_plane(
            cand,
            (limit - s.z) / d.z,
            s.z >= limit,
            HIT_MISS,
            Vector3::new(0.0, 0.0, -1.0),
        );
    }
}

/// Tests a single occupied voxel's Minkowski-expanded AABB with ghost-edge normal suppression.
#[inline]
fn test_voxel_cell(
    cell: Vector3i,
    cell_idx: usize,
    grid: &GridSweepContext<'_>,
    ray: &RaySweep,
    slab: &SlabYZ,
    cand: &mut VoxelSweepCandidate,
) {
    let cx = cell.x;
    let cy = cell.y;
    let cz = cell.z;
    let r = ray.radius;
    let vx_min = grid.orig.x + cx as f32 * grid.vs - r;
    let vx_max = vx_min + grid.vs + r + r;

    let mut t_enter = slab.tyz_enter;
    let mut t_exit = slab.tyz_exit;
    let mut n_axis = slab.nyz_axis;
    let mut n_sign = slab.nyz_sign;

    if ray.abs_d.x < 1e-8 {
        if ray.start.x < vx_min || ray.start.x > vx_max {
            return;
        }
    } else {
        let mut tx1 = (vx_min - ray.start.x) * ray.inv_d.x;
        let mut tx2 = (vx_max - ray.start.x) * ray.inv_d.x;
        let mut nx_slab = -1.0f32;
        if tx1 > tx2 {
            core::mem::swap(&mut tx1, &mut tx2);
            nx_slab = 1.0;
        }
        if tx1 > t_enter {
            t_enter = tx1;
            n_axis = 0;
            n_sign = nx_slab;
        }
        if tx2 < t_exit {
            t_exit = tx2;
        }
        if t_enter > t_exit || t_exit < 0.0 || t_enter > 1.0 {
            return;
        }
    }

    let mats = grid.materials;
    let t_hit: f32;
    let mut hnx = 0.0f32;
    let mut hny = 0.0f32;
    let mut hnz = 0.0f32;

    if t_enter >= 0.0 {
        if t_enter > cand.best_t + 1e-5 {
            return;
        }
        t_hit = t_enter;
        if n_axis == 0 {
            hnx = n_sign;
            if (hnx < 0.0 && cx > 0 && mats[cell_idx - 1] != 0)
                || (hnx > 0.0 && cx + 1 < grid.gw && mats[cell_idx + 1] != 0)
            {
                return;
            }
            if ray.disp.x * hnx >= 0.0 {
                return;
            }
        } else if n_axis == 1 {
            hny = n_sign;
            if (hny < 0.0 && cy > 0 && mats[cell_idx - grid.gw_u] != 0)
                || (hny > 0.0 && cy + 1 < grid.gh && mats[cell_idx + grid.gw_u] != 0)
            {
                return;
            }
            if ray.disp.y * hny >= 0.0 {
                return;
            }
        } else {
            hnz = n_sign;
            if (hnz < 0.0 && cz > 0 && mats[cell_idx - grid.stride_z] != 0)
                || (hnz > 0.0 && cz + 1 < grid.gd && mats[cell_idx + grid.stride_z] != 0)
            {
                return;
            }
            if ray.disp.z * hnz >= 0.0 {
                return;
            }
        }
    } else {
        if 0.0 > cand.best_t + 1e-5 {
            return;
        }
        t_hit = 0.0;
        let mut best_d = f32::INFINITY;
        if ray.disp.x > 0.0 && (cx == 0 || mats[cell_idx - 1] == 0) {
            let d0 = (ray.start.x - vx_min).abs();
            if d0 < best_d {
                best_d = d0;
                hnx = -1.0;
                hny = 0.0;
                hnz = 0.0;
            }
        }
        if ray.disp.x < 0.0 && (cx + 1 >= grid.gw || mats[cell_idx + 1] == 0) {
            let d1 = (vx_max - ray.start.x).abs();
            if d1 < best_d {
                best_d = d1;
                hnx = 1.0;
                hny = 0.0;
                hnz = 0.0;
            }
        }
        if ray.disp.y > 0.0 && (cy == 0 || mats[cell_idx - grid.gw_u] == 0) {
            let d2 = (ray.start.y - slab.vy_min).abs();
            if d2 < best_d {
                best_d = d2;
                hnx = 0.0;
                hny = -1.0;
                hnz = 0.0;
            }
        }
        if ray.disp.y < 0.0 && (cy + 1 >= grid.gh || mats[cell_idx + grid.gw_u] == 0) {
            let d3 = (slab.vy_max - ray.start.y).abs();
            if d3 < best_d {
                best_d = d3;
                hnx = 0.0;
                hny = 1.0;
                hnz = 0.0;
            }
        }
        if ray.disp.z > 0.0 && (cz == 0 || mats[cell_idx - grid.stride_z] == 0) {
            let d4 = (ray.start.z - slab.vz_min).abs();
            if d4 < best_d {
                best_d = d4;
                hnx = 0.0;
                hny = 0.0;
                hnz = -1.0;
            }
        }
        if ray.disp.z < 0.0 && (cz + 1 >= grid.gd || mats[cell_idx + grid.stride_z] == 0) {
            let d5 = (slab.vz_max - ray.start.z).abs();
            if d5 < best_d {
                best_d = d5;
                hnx = 0.0;
                hny = 0.0;
                hnz = 1.0;
            }
        }
        if best_d.is_infinite() {
            return;
        }
    }

    let hpx = ray.start.x + ray.disp.x * t_hit - (grid.orig.x + cx as f32 * grid.vs + grid.half_vs);
    let hpy = ray.start.y + ray.disp.y * t_hit - (grid.orig.y + cy as f32 * grid.vs + grid.half_vs);
    let hpz = ray.start.z + ray.disp.z * t_hit - (grid.orig.z + cz as f32 * grid.vs + grid.half_vs);
    let center_dist_sq = hpx * hpx + hpy * hpy + hpz * hpz;

    if t_hit < cand.best_t - 1e-5
        || ((t_hit - cand.best_t).abs() <= 1e-5
            && cand.best_type == HIT_VOXEL
            && center_dist_sq < cand.best_center_dist_sq)
    {
        cand.best_t = t_hit;
        cand.best_type = HIT_VOXEL;
        cand.best_nx = hnx;
        cand.best_ny = hny;
        cand.best_nz = hnz;
        cand.best_cx = cx;
        cand.best_cy = cy;
        cand.best_cz = cz;
        cand.best_center_dist_sq = center_dist_sq;
    }
}

/// Evaluates the hoisted Z slab for row `cz`. Returns `None` if the ray misses the slab.
#[inline]
fn eval_z_slab(
    cz: i32,
    grid: &GridSweepContext<'_>,
    ray: &RaySweep,
    best_t: f32,
) -> Option<(f32, f32, f32, f32, f32)> {
    let r = ray.radius;
    let vz_min = grid.orig.z + cz as f32 * grid.vs - r;
    let vz_max = vz_min + grid.vs + r + r;
    if ray.abs_d.z < 1e-8 {
        if ray.start.z < vz_min || ray.start.z > vz_max {
            return None;
        }
        return Some((f32::NEG_INFINITY, f32::INFINITY, 0.0, vz_min, vz_max));
    }
    let tz1 = (vz_min - ray.start.z) * ray.inv_d.z;
    let tz2 = (vz_max - ray.start.z) * ray.inv_d.z;
    let (tz_enter, tz_exit, nz_slab) = if tz1 <= tz2 {
        (tz1, tz2, -1.0)
    } else {
        (tz2, tz1, 1.0)
    };
    if tz_exit < 0.0 || tz_enter > best_t + 1e-5 || tz_enter > 1.0 {
        return None;
    }
    Some((tz_enter, tz_exit, nz_slab, vz_min, vz_max))
}

/// Evaluates the hoisted Y slab combined with Z slab bounds. Returns `None` if culled.
#[inline]
fn eval_yz_slab(
    cy: i32,
    grid: &GridSweepContext<'_>,
    ray: &RaySweep,
    z_slab: (f32, f32, f32, f32, f32),
    best_t: f32,
) -> Option<SlabYZ> {
    let (tz_enter, tz_exit, nz_slab, vz_min, vz_max) = z_slab;
    let r = ray.radius;
    let vy_min = grid.orig.y + cy as f32 * grid.vs - r;
    let vy_max = vy_min + grid.vs + r + r;
    let mut tyz_enter = tz_enter;
    let mut tyz_exit = tz_exit;
    let mut nyz_axis = 2;
    let mut nyz_sign = nz_slab;

    if ray.abs_d.y < 1e-8 {
        if ray.start.y < vy_min || ray.start.y > vy_max {
            return None;
        }
    } else {
        let mut ty1 = (vy_min - ray.start.y) * ray.inv_d.y;
        let mut ty2 = (vy_max - ray.start.y) * ray.inv_d.y;
        let mut ny_slab = -1.0f32;
        if ty1 > ty2 {
            core::mem::swap(&mut ty1, &mut ty2);
            ny_slab = 1.0;
        }
        if ty1 > tyz_enter {
            tyz_enter = ty1;
            nyz_axis = 1;
            nyz_sign = ny_slab;
        }
        if ty2 < tyz_exit {
            tyz_exit = ty2;
        }
        if tyz_enter > tyz_exit || tyz_exit < 0.0 || tyz_enter > best_t + 1e-5 || tyz_enter > 1.0 {
            return None;
        }
    }

    Some(SlabYZ {
        tyz_enter,
        tyz_exit,
        nyz_axis,
        nyz_sign,
        vy_min,
        vy_max,
        vz_min,
        vz_max,
    })
}

/// Sweeps an axis-aligned box of grid cells in front-to-back order using hoisted Z/Y slabs.
fn sweep_voxel_box(
    bmin: Vector3i,
    bmax: Vector3i,
    grid: &GridSweepContext<'_>,
    ray: &RaySweep,
    last_pierced_cell: i32,
    cand: &mut VoxelSweepCandidate,
) {
    if bmin.x > bmax.x || bmin.y > bmax.y || bmin.z > bmax.z {
        return;
    }

    let (z_start, z_end, z_step) = if ray.disp.z >= 0.0 {
        (bmin.z, bmax.z + 1, 1)
    } else {
        (bmax.z, bmin.z - 1, -1)
    };
    let (y_start, y_end, y_step) = if ray.disp.y >= 0.0 {
        (bmin.y, bmax.y + 1, 1)
    } else {
        (bmax.y, bmin.y - 1, -1)
    };
    let (x_start, x_end, x_step) = if ray.disp.x >= 0.0 {
        (bmin.x, bmax.x + 1, 1)
    } else {
        (bmax.x, bmin.x - 1, -1)
    };

    let mut cz = z_start;
    while cz != z_end {
        let Some(z_slab) = eval_z_slab(cz, grid, ray, cand.best_t) else {
            cz += z_step;
            continue;
        };
        let z_off = cz as usize * grid.stride_z;

        let mut cy = y_start;
        while cy != y_end {
            let Some(slab) = eval_yz_slab(cy, grid, ray, z_slab, cand.best_t) else {
                cy += y_step;
                continue;
            };
            let row_off = z_off + cy as usize * grid.gw_u;

            let mut cx = x_start;
            while cx != x_end {
                let cell_idx = row_off + cx as usize;
                if grid.materials[cell_idx] != 0 && cell_idx as i32 != last_pierced_cell {
                    test_voxel_cell(
                        Vector3i::new(cx, cy, cz),
                        cell_idx,
                        grid,
                        ray,
                        &slab,
                        cand,
                    );
                }
                cx += x_step;
            }
            cy += y_step;
        }
        cz += z_step;
    }
}

/// Leading-face-deduplicated 3D Amanatides & Woo fat-ray DDA for long high-speed sweeps.
fn sweep_voxel_grid_dda(
    bmin: Vector3i,
    bmax: Vector3i,
    grid: &GridSweepContext<'_>,
    ray: &RaySweep,
    last_pierced_cell: i32,
    cand: &mut VoxelSweepCandidate,
) {
    let pad_cells = ((ray.radius + 0.005) * grid.inv_vs).ceil() as i32;
    let mut ray_cx = ((ray.start.x - grid.orig.x) * grid.inv_vs).floor() as i32;
    let mut ray_cy = ((ray.start.y - grid.orig.y) * grid.inv_vs).floor() as i32;
    let mut ray_cz = ((ray.start.z - grid.orig.z) * grid.inv_vs).floor() as i32;

    let end = ray.start + ray.disp;
    let end_cx = ((end.x - grid.orig.x) * grid.inv_vs).floor() as i32;
    let end_cy = ((end.y - grid.orig.y) * grid.inv_vs).floor() as i32;
    let end_cz = ((end.z - grid.orig.z) * grid.inv_vs).floor() as i32;

    let step_x = if ray.disp.x > 0.0 {
        1
    } else if ray.disp.x < 0.0 {
        -1
    } else {
        0
    };
    let step_y = if ray.disp.y > 0.0 {
        1
    } else if ray.disp.y < 0.0 {
        -1
    } else {
        0
    };
    let step_z = if ray.disp.z > 0.0 {
        1
    } else if ray.disp.z < 0.0 {
        -1
    } else {
        0
    };

    let (mut t_max_x, t_delta_x) = if step_x != 0 {
        let next_bx = grid.orig.x + (ray_cx + i32::from(step_x > 0)) as f32 * grid.vs;
        (
            (next_bx - ray.start.x) * ray.inv_d.x,
            (grid.vs * ray.inv_d.x).abs(),
        )
    } else {
        (f32::INFINITY, f32::INFINITY)
    };
    let (mut t_max_y, t_delta_y) = if step_y != 0 {
        let next_by = grid.orig.y + (ray_cy + i32::from(step_y > 0)) as f32 * grid.vs;
        (
            (next_by - ray.start.y) * ray.inv_d.y,
            (grid.vs * ray.inv_d.y).abs(),
        )
    } else {
        (f32::INFINITY, f32::INFINITY)
    };
    let (mut t_max_z, t_delta_z) = if step_z != 0 {
        let next_bz = grid.orig.z + (ray_cz + i32::from(step_z > 0)) as f32 * grid.vs;
        (
            (next_bz - ray.start.z) * ray.inv_d.z,
            (grid.vs * ray.inv_d.z).abs(),
        )
    } else {
        (f32::INFINITY, f32::INFINITY)
    };

    let t_slack = (ray.radius * 1.732_050_8 + 0.01) / ray.disp_len_sq.sqrt();
    let mut t_curr = 0.0f32;
    // Step budget must span the full unclamped ray travel (including air outside the grid).
    let max_steps =
        (end_cx - ray_cx).abs() + (end_cy - ray_cy).abs() + (end_cz - ray_cz).abs() + 8;
    let mut last_axis: i32 = -1;

    for _ in 0..max_steps {
        if t_curr > 1.0 {
            break;
        }
        if cand.best_type == HIT_VOXEL && t_curr - t_slack > cand.best_t + 1e-5 {
            break;
        }

        let (sub_min, sub_max) = match last_axis {
            0 => {
                let fx = ray_cx + step_x * pad_cells;
                (
                    Vector3i::new(
                        fx.max(bmin.x),
                        (ray_cy - pad_cells).max(bmin.y),
                        (ray_cz - pad_cells).max(bmin.z),
                    ),
                    Vector3i::new(
                        fx.min(bmax.x),
                        (ray_cy + pad_cells).min(bmax.y),
                        (ray_cz + pad_cells).min(bmax.z),
                    ),
                )
            }
            1 => {
                let fy = ray_cy + step_y * pad_cells;
                (
                    Vector3i::new(
                        (ray_cx - pad_cells).max(bmin.x),
                        fy.max(bmin.y),
                        (ray_cz - pad_cells).max(bmin.z),
                    ),
                    Vector3i::new(
                        (ray_cx + pad_cells).min(bmax.x),
                        fy.min(bmax.y),
                        (ray_cz + pad_cells).min(bmax.z),
                    ),
                )
            }
            2 => {
                let fz = ray_cz + step_z * pad_cells;
                (
                    Vector3i::new(
                        (ray_cx - pad_cells).max(bmin.x),
                        (ray_cy - pad_cells).max(bmin.y),
                        fz.max(bmin.z),
                    ),
                    Vector3i::new(
                        (ray_cx + pad_cells).min(bmax.x),
                        (ray_cy + pad_cells).min(bmax.y),
                        fz.min(bmax.z),
                    ),
                )
            }
            _ => (
                Vector3i::new(
                    (ray_cx - pad_cells).max(bmin.x),
                    (ray_cy - pad_cells).max(bmin.y),
                    (ray_cz - pad_cells).max(bmin.z),
                ),
                Vector3i::new(
                    (ray_cx + pad_cells).min(bmax.x),
                    (ray_cy + pad_cells).min(bmax.y),
                    (ray_cz + pad_cells).min(bmax.z),
                ),
            ),
        };

        sweep_voxel_box(sub_min, sub_max, grid, ray, last_pierced_cell, cand);

        if t_max_x < t_max_y {
            if t_max_x < t_max_z {
                t_curr = t_max_x;
                t_max_x += t_delta_x;
                ray_cx += step_x;
                last_axis = 0;
            } else {
                t_curr = t_max_z;
                t_max_z += t_delta_z;
                ray_cz += step_z;
                last_axis = 2;
            }
        } else if t_max_y < t_max_z {
            t_curr = t_max_y;
            t_max_y += t_delta_y;
            ray_cy += step_y;
            last_axis = 1;
        } else {
            t_curr = t_max_z;
            t_max_z += t_delta_z;
            ray_cz += step_z;
            last_axis = 2;
        }
    }
}

/// Sweeps the ball against occupied cells inside the active plot bounds of `VoxelGrid`.
fn sweep_voxel_grid_hit(
    grid: &GridSweepContext<'_>,
    ray: &RaySweep,
    last_pierced_cell: i32,
    cand: &mut VoxelSweepCandidate,
) {
    let pad = ray.radius + 0.005;
    let end = ray.start + ray.disp;
    let min_x =
        (((ray.start.x.min(end.x) - pad - grid.orig.x) * grid.inv_vs).floor() as i32).max(grid.act_min.x);
    let max_x =
        (((ray.start.x.max(end.x) + pad - grid.orig.x) * grid.inv_vs).floor() as i32).min(grid.act_max.x);
    let min_y =
        (((ray.start.y.min(end.y) - pad - grid.orig.y) * grid.inv_vs).floor() as i32).max(grid.act_min.y);
    let max_y =
        (((ray.start.y.max(end.y) + pad - grid.orig.y) * grid.inv_vs).floor() as i32).min(grid.act_max.y);
    let min_z =
        (((ray.start.z.min(end.z) - pad - grid.orig.z) * grid.inv_vs).floor() as i32).max(grid.act_min.z);
    let max_z =
        (((ray.start.z.max(end.z) + pad - grid.orig.z) * grid.inv_vs).floor() as i32).min(grid.act_max.z);

    if min_x > max_x || min_y > max_y || min_z > max_z {
        return;
    }

    let bmin = Vector3i::new(min_x, min_y, min_z);
    let bmax = Vector3i::new(max_x, max_y, max_z);
    let span_cells = (max_x - min_x + 1) * (max_y - min_y + 1) * (max_z - min_z + 1);
    if span_cells > LONG_SWEEP_CELL_THRESHOLD {
        sweep_voxel_grid_dda(bmin, bmax, grid, ray, last_pierced_cell, cand);
    } else {
        sweep_voxel_box(bmin, bmax, grid, ray, last_pierced_cell, cand);
    }
}

/// Applies calibrated 1-hop forecourt bounce (`[2.35, 3.25]` apex) or deactivates on 2nd bounce.
/// Returns `true` if the ball survived the bounce, `false` if double-bounce miss ended it.
fn apply_forecourt_hop(
    ball_idx: usize,
    ball: &mut BallKinematics,
    normal: Vector3,
    cfg: &BatchWorldConfig,
    hits: &mut BallBatchHits,
) -> bool {
    ball.forecourt_bounces += 1;
    if ball.forecourt_bounces >= 2 {
        ball.bits &= !BIT_ACTIVE;
        emit_hit(hits, ball_idx, HIT_MISS, -1, ball.pos, normal, 1);
        return false;
    }

    ball.pos += normal * SURFACE_EPSILON;
    let mut reflected = reflect_vec(ball.vel, normal);
    let g_hop = cfg.return_gravity.max(1.0);
    ball.ret_grav = g_hop;
    let vy_min = (2.0 * g_hop * (FORECOURT_HOP_APEX_MIN - ball.pos.y).max(0.45)).sqrt();
    let vy_max = (2.0 * g_hop * (FORECOURT_HOP_APEX_MAX - ball.pos.y).max(0.85)).sqrt();
    reflected.y = (reflected.y.abs() * 0.80).clamp(vy_min, vy_max);
    reflected.z = reflected.z.max(MIN_RETURN_VZ);
    ball.vel = reflected;
    ball.speed = ball.vel.length();
    emit_hit(hits, ball_idx, HIT_FORECOURT_HOP, -1, ball.pos, normal, 0);
    true
}

/// Resolves a court wall bounce (including 1-hop forecourt bounce and return calibration).
fn resolve_wall_bounce(
    ball_idx: usize,
    ball: &mut BallKinematics,
    best_normal: Vector3,
    prev_vz: f32,
    cfg: &BatchWorldConfig,
    hits: &mut BallBatchHits,
) -> bool {
    let is_forecourt_ground =
        best_normal.y > 0.5 && ball.pos.z >= cfg.forecourt_z && prev_vz > 0.0;
    if is_forecourt_ground {
        return apply_forecourt_hop(ball_idx, ball, best_normal, cfg, hits);
    }

    ball.pos += best_normal * SURFACE_EPSILON;
    let reflected = reflect_vec(ball.vel, best_normal);
    if reflected.z > 0.0 {
        ball.bits &= !SPLIT_GEN_MASK;
        ball.spin_y = 0.0;
        ball.vel = reflected;
        if prev_vz <= 0.0 || ball.pos.z < cfg.forecourt_z {
            calibrate_return_velocity(
                ball.pos,
                &mut ball.vel,
                &mut ball.speed,
                &mut ball.ret_grav,
                ball.radius,
                cfg,
                1.0,
            );
        } else {
            ball.vel.z = ball.vel.z.max(MIN_RETURN_VZ);
            ball.speed = ball.vel.length();
        }
    } else {
        ball.vel = enforce_speed_and_min_vz(reflected, ball.speed);
    }
    emit_hit(hits, ball_idx, HIT_WALL, -1, ball.pos, best_normal, 0);
    true
}

/// Resolves a voxel impact (Speed-Armor, Resonance Crystal, Bumper, Pierce, Magma Slag, return).
fn resolve_voxel_bounce(
    ball_idx: usize,
    ball: &mut BallKinematics,
    cand: &VoxelSweepCandidate,
    cfg: &BatchWorldConfig,
    grid: &GridSweepContext<'_>,
    hits: &mut BallBatchHits,
) -> bool {
    let best_normal = Vector3::new(cand.best_nx, cand.best_ny, cand.best_nz);
    let prev_vz = ball.vel.z;
    let cell_idx = (cand.best_cx as usize)
        + grid.gw_u * (cand.best_cy as usize)
        + grid.stride_z * (cand.best_cz as usize);
    let mat_id = grid.materials.get(cell_idx).copied().unwrap_or(0);
    let kind = grid.mat_kind.get(mat_id as usize).copied().unwrap_or(1);
    let g_fl = grid.flags_grid.get(cell_idx).copied().unwrap_or(0);
    let shielded = (g_fl & FLAG_SHIELDED) != 0 && ball.element != ELEM_LIGHTNING;
    let indestructible =
        kind == KIND_INDESTRUCTIBLE || kind == KIND_VAULT_GATE || kind == KIND_BUMPER;
    let is_forecourt_voxel_floor =
        cand.best_ny > 0.5 && ball.pos.z >= cfg.forecourt_z && prev_vz > 0.0;

    if ball.pos.z < cfg.forecourt_z {
        ball.forecourt_bounces = 0;
    }

    let impact_speed = ball.speed.max(ball.vel.length());
    let speed_armor_deflect = kind == KIND_SPEED_ARMOR && impact_speed < SPEED_ARMOR_MIN_SPEED;
    let resonance_shatter =
        kind == KIND_RESONANCE_CRYSTAL && impact_speed <= RESONANCE_CRYSTAL_MAX_SPEED;
    let resonance_chime =
        kind == KIND_RESONANCE_CRYSTAL && impact_speed > RESONANCE_CRYSTAL_MAX_SPEED;

    let voxel_hit_type = if speed_armor_deflect {
        HIT_SPEED_DEFLECT
    } else if resonance_shatter {
        HIT_RESONANCE_SHATTER
    } else if resonance_chime {
        HIT_RESONANCE_CHIME
    } else {
        HIT_VOXEL
    };
    emit_hit(
        hits,
        ball_idx,
        voxel_hit_type,
        cell_idx as i32,
        ball.pos,
        best_normal,
        mat_id as i32,
    );

    if kind == KIND_BUMPER {
        ball.pos += best_normal * SURFACE_EPSILON;
        ball.speed = (ball.speed * BUMPER_SPEED_MULT).min(MAX_BALL_SPEED);
        let reflected = reflect_vec(ball.vel, best_normal);
        if reflected.z > 0.0 {
            ball.bits &= !SPLIT_GEN_MASK;
            ball.spin_y = 0.0;
            ball.vel = reflected;
            calibrate_return_velocity(
                ball.pos,
                &mut ball.vel,
                &mut ball.speed,
                &mut ball.ret_grav,
                ball.radius,
                cfg,
                BUMPER_RETURN_BOOST_MULT,
            );
        } else {
            ball.vel = enforce_speed_and_min_vz(reflected, ball.speed);
        }
        return true;
    }

    if ball.pierce > 0 && !shielded && !indestructible && !speed_armor_deflect && !resonance_chime {
        ball.pierce -= 1;
        if ball.pierce <= 0 {
            ball.bits &= !BIT_METEOR;
        }
        ball.last_pierced_cell = cell_idx as i32;
        let dir = if ball.vel.length_squared() > 1e-6 {
            ball.vel.normalized()
        } else {
            Vector3::FORWARD
        };
        ball.pos += dir * (grid.vs * 0.25);
        return true;
    }

    if is_forecourt_voxel_floor {
        return apply_forecourt_hop(ball_idx, ball, best_normal, cfg, hits);
    }

    ball.pos += best_normal * SURFACE_EPSILON;
    let mut reflected = reflect_vec(ball.vel, best_normal);
    if kind == KIND_MAGMA_SLAG && ball.element != ELEM_FROST {
        let h = ((cand.best_cx.wrapping_mul(73_856_093))
            ^ (cand.best_cy.wrapping_mul(19_349_663))
            ^ (cand.best_cz.wrapping_mul(83_492_791)))
            & 255;
        let side = (h as f32 / 255.0 - 0.5) * 0.55;
        reflected.x += side * ball.speed;
    }
    if reflected.z > 0.0 {
        ball.bits &= !SPLIT_GEN_MASK;
        ball.spin_y = 0.0;
        ball.vel = reflected;
        if prev_vz <= 0.0 || ball.pos.z < cfg.forecourt_z {
            calibrate_return_velocity(
                ball.pos,
                &mut ball.vel,
                &mut ball.speed,
                &mut ball.ret_grav,
                ball.radius,
                cfg,
                1.0,
            );
        } else {
            ball.vel.z = ball.vel.z.max(MIN_RETURN_VZ);
            ball.speed = ball.vel.length();
        }
    } else {
        ball.vel = enforce_speed_and_min_vz(reflected, ball.speed);
    }
    true
}

/// Resolves a wall, miss-plane, or voxel impact, emitting flat hit events and updating ball state.
/// Returns `true` to continue sub-bouncing, `false` if the ball was deactivated.
fn resolve_voxel_or_wall_bounce(
    ball_idx: usize,
    ball: &mut BallKinematics,
    cand: &VoxelSweepCandidate,
    cfg: &BatchWorldConfig,
    grid: &GridSweepContext<'_>,
    hits: &mut BallBatchHits,
) -> bool {
    if cand.best_type == HIT_MISS {
        ball.bits &= !BIT_ACTIVE;
        emit_hit(hits, ball_idx, HIT_MISS, -1, ball.pos, Vector3::FORWARD, 0);
        return false;
    }

    let best_normal = Vector3::new(cand.best_nx, cand.best_ny, cand.best_nz);
    let prev_vz = ball.vel.z;
    ball.any_bounce = true;

    if cand.best_type == HIT_WALL {
        return resolve_wall_bounce(ball_idx, ball, best_normal, prev_vz, cfg, hits);
    }
    if cand.best_type == HIT_VOXEL {
        return resolve_voxel_bounce(ball_idx, ball, cand, cfg, grid, hits);
    }

    true
}

/// Integrates one active ball across up to `MAX_SUB_BOUNCES` swept sub-steps.
fn integrate_ball_step(
    ball_idx: usize,
    ball: &mut BallKinematics,
    dt: f32,
    cfg: &BatchWorldConfig,
    grid: &GridSweepContext<'_>,
    split_gates: &[f32],
    hits: &mut BallBatchHits,
) {
    let mut remaining_t = dt;

    for _ in 0..MAX_SUB_BOUNCES {
        if remaining_t <= 1e-6 || (ball.bits & BIT_ACTIVE) == 0 {
            break;
        }

        let is_returning = ball.vel.z > 0.0;
        let dt_eff = if is_returning && ball.element == ELEM_FROST {
            remaining_t * FROST_CRYO_BRAKE_MULT
        } else {
            remaining_t
        };

        if is_returning {
            ball.vel.y -= ball.ret_grav * dt_eff;
        }
        if ball.spin_y.abs() > 1e-5 {
            ball.vel.x += ball.spin_y * ball.speed * MAGNUS_ACCEL_COEFF * dt_eff;
            if !is_returning {
                ball.vel = enforce_speed_and_min_vz(ball.vel, ball.speed);
            }
        }

        let disp = ball.vel * dt_eff;
        let disp_len_sq = disp.length_squared();
        if disp_len_sq <= 1e-10 {
            break;
        }

        test_split_gate_crossing(ball_idx, ball, disp, split_gates, hits);

        let ray = RaySweep::new(ball.pos, disp, disp_len_sq, ball.radius);
        let mut cand = VoxelSweepCandidate::none();
        sweep_court_walls(cfg, grid, &ray, &mut cand);
        sweep_voxel_grid_hit(grid, &ray, ball.last_pierced_cell, &mut cand);

        if cand.best_type == HIT_NONE {
            ball.pos += disp;
            break;
        }

        ball.pos += disp * cand.best_t;
        // Refund unused gravity for the post-impact portion so sub-bounces never double-apply gravity.
        if is_returning {
            ball.vel.y += ball.ret_grav * dt_eff * (1.0 - cand.best_t).max(0.0);
        }

        if !resolve_voxel_or_wall_bounce(ball_idx, ball, &cand, cfg, grid, hits) {
            break;
        }

        remaining_t = if cand.best_t > 1e-6 {
            remaining_t * (1.0 - cand.best_t).max(0.0)
        } else {
            (remaining_t - 1e-5).max(0.0)
        };
    }

    if (ball.bits & BIT_ACTIVE) != 0 {
        let r = ball.radius;
        ball.pos.x = ball.pos.x.clamp(cfg.court_min.x + r, cfg.court_max.x - r);
        let floor_clamp = if ball.pos.z >= grid.grid_max_z {
            cfg.apron_y + r
        } else {
            cfg.court_min.y + r
        };
        ball.pos.y = ball.pos.y.clamp(floor_clamp, cfg.court_max.y - r);
        ball.pos.z = ball.pos.z.max(cfg.court_min.z + r);

        // Never re-normalize returning balls so the Newtonian gravity arc stays exact.
        if ball.vel.z <= 0.0
            && (ball.any_bounce
                || ball.vel.z.abs() < SIN_MIN_VZ_ANGLE * ball.speed - 1e-4
                || (ball.vel.length_squared() - ball.speed * ball.speed).abs() > 1e-3)
        {
            ball.vel = enforce_speed_and_min_vz(ball.vel, ball.speed);
        }
    }
}

/// Scans a tight proximity shell (`1.85 u`) around an active Lightning ball and emits at most one
/// `HIT_LIGHTNING_FLYBY` arc targeting the closest solid non-bedrock voxel, throttled per ball ID.
fn scan_lightning_flyby(
    ball_idx: usize,
    ball_id: i32,
    ball: &BallKinematics,
    grid: &GridSweepContext<'_>,
    flyby_cooldowns: &mut [f32; FLYBY_COOLDOWN_SLOTS],
    hits: &mut BallBatchHits,
) {
    if ball.element != ELEM_LIGHTNING || (ball.bits & BIT_ACTIVE) == 0 {
        return;
    }
    let cd_slot = if ball_id >= 0 {
        (ball_id as usize) & (FLYBY_COOLDOWN_SLOTS - 1)
    } else {
        ball_idx & (FLYBY_COOLDOWN_SLOTS - 1)
    };
    if flyby_cooldowns[cd_slot] > 0.0 {
        return;
    }

    let r = LIGHTNING_FLYBY_RADIUS;
    let r_sq = r * r;
    let p = ball.pos;
    let min_x = (((p.x - r - grid.orig.x) * grid.inv_vs).floor() as i32).max(grid.act_min.x);
    let max_x = (((p.x + r - grid.orig.x) * grid.inv_vs).floor() as i32).min(grid.act_max.x);
    // Exclude y == 0 bedrock floor layer from fly-by targeting.
    let min_y = (((p.y - r - grid.orig.y) * grid.inv_vs).floor() as i32).max(grid.act_min.y.max(1));
    let max_y = (((p.y + r - grid.orig.y) * grid.inv_vs).floor() as i32).min(grid.act_max.y);
    let min_z = (((p.z - r - grid.orig.z) * grid.inv_vs).floor() as i32).max(grid.act_min.z);
    let max_z = (((p.z + r - grid.orig.z) * grid.inv_vs).floor() as i32).min(grid.act_max.z);

    if min_x > max_x || min_y > max_y || min_z > max_z {
        return;
    }

    let mut best_dist_sq = r_sq;
    let mut best_cell_idx: i32 = -1;
    let mut best_pos = Vector3::ZERO;
    let mut best_packed_coords: i32 = 0;

    for cz in min_z..=max_z {
        let wz = grid.orig.z + cz as f32 * grid.vs + grid.half_vs;
        let dz = wz - p.z;
        let dz_sq = dz * dz;
        if dz_sq > best_dist_sq {
            continue;
        }
        let z_off = cz as usize * grid.stride_z;

        for cy in min_y..=max_y {
            let wy = grid.orig.y + cy as f32 * grid.vs + grid.half_vs;
            let dy = wy - p.y;
            let dyz_sq = dz_sq + dy * dy;
            if dyz_sq > best_dist_sq {
                continue;
            }
            let row_off = z_off + cy as usize * grid.gw_u;

            for cx in min_x..=max_x {
                let cell_idx = row_off + cx as usize;
                let mat_id = grid.materials[cell_idx];
                if mat_id == 0 {
                    continue;
                }
                let kind = grid.mat_kind.get(mat_id as usize).copied().unwrap_or(1);
                if kind == KIND_INDESTRUCTIBLE
                    || kind == KIND_VAULT_GATE
                    || kind == KIND_BUMPER
                    || kind == KIND_SPEED_ARMOR
                    || kind == KIND_RESONANCE_CRYSTAL
                {
                    continue;
                }
                let wx = grid.orig.x + cx as f32 * grid.vs + grid.half_vs;
                let dx = wx - p.x;
                let dist_sq = dyz_sq + dx * dx;
                if dist_sq <= best_dist_sq {
                    best_dist_sq = dist_sq;
                    best_cell_idx = cell_idx as i32;
                    best_pos = Vector3::new(wx, wy, wz);
                    best_packed_coords = (cx & 0xFF) | ((cy & 0xFF) << 8) | ((cz & 0xFF) << 16);
                }
            }
        }
    }

    if best_cell_idx >= 0 {
        flyby_cooldowns[cd_slot] = LIGHTNING_FLYBY_COOLDOWN;
        let to_voxel = best_pos - p;
        let arc_normal = if to_voxel.length_squared() > 1e-6 {
            to_voxel.normalized()
        } else {
            Vector3::UP
        };
        emit_hit(
            hits,
            ball_idx,
            HIT_LIGHTNING_FLYBY,
            best_cell_idx,
            best_pos,
            arc_normal,
            best_packed_coords,
        );
    }
}

/// Steps up to `N` balls in SoA arrays against `VoxelGrid.materials`, court boundaries,
/// and mid-corridor split gates.
#[allow(clippy::too_many_arguments)]
#[must_use]
pub fn step_balls_batch_in_place(
    cfg: &BatchWorldConfig,
    dt: f32,
    pos: &mut [Vector3],
    prev_pos: &mut [Vector3],
    vel: &mut [Vector3],
    params: &mut [f32],
    flags_i32: &mut [i32],
    materials: &[u8],
    mat_kind: &[u8],
    flags_grid: &[u8],
    split_gates: &[f32],
    flyby_cooldowns: &mut [f32; FLYBY_COOLDOWN_SLOTS],
    ball_spins: &[f32],
) -> BallBatchHits {
    let mut hits = BallBatchHits::default();
    if dt <= 0.0 || cfg.grid_w <= 0 || cfg.grid_h <= 0 || cfg.grid_d <= 0 || cfg.voxel_size <= 0.01 {
        return hits;
    }

    for cd in flyby_cooldowns.iter_mut() {
        *cd = (*cd - dt).max(0.0);
    }

    let n_balls = pos
        .len()
        .min(prev_pos.len())
        .min(vel.len())
        .min(params.len() / 4)
        .min(flags_i32.len() / 6);

    let gw = cfg.grid_w;
    let gh = cfg.grid_h;
    let gd = cfg.grid_d;
    let gw_u = gw as usize;
    let stride_z = gw_u * (gh as usize);
    let total_cells = stride_z * (gd as usize);
    if materials.len() < total_cells {
        return hits;
    }

    let act_min_x = cfg.active_min.x.clamp(0, gw - 1);
    let act_max_x = cfg.active_max.x.clamp(act_min_x, gw - 1);
    let act_min_y = cfg.active_min.y.clamp(0, gh - 1);
    let act_max_y = cfg.active_max.y.clamp(act_min_y, gh - 1);
    let act_min_z = cfg.active_min.z.clamp(0, gd - 1);
    let act_max_z = cfg.active_max.z.clamp(act_min_z, gd - 1);

    let grid = GridSweepContext {
        gw,
        gh,
        gd,
        gw_u,
        stride_z,
        vs: cfg.voxel_size,
        inv_vs: 1.0 / cfg.voxel_size,
        half_vs: cfg.voxel_size * 0.5,
        orig: cfg.origin,
        grid_max_z: cfg.origin.z + gd as f32 * cfg.voxel_size,
        act_min: Vector3i::new(act_min_x, act_min_y, act_min_z),
        act_max: Vector3i::new(act_max_x, act_max_y, act_max_z),
        materials,
        mat_kind,
        flags_grid,
    };

    for b in 0..n_balls {
        let f_base = b * 6;
        let p_base = b * 4;
        let bits = flags_i32[f_base + 1];
        if (bits & BIT_ACTIVE) == 0 {
            continue;
        }

        let b_vel = vel[b];
        if b_vel.length_squared() <= 1e-8 {
            continue;
        }

        let raw_speed = params[p_base];
        let raw_spin = ball_spins.get(b).copied().unwrap_or(0.0);
        let spin_y = if raw_spin.is_finite() {
            raw_spin.clamp(-MAX_BALL_SPIN_Y, MAX_BALL_SPIN_Y)
        } else {
            0.0
        };
        let mut ball = BallKinematics {
            pos: pos[b],
            vel: b_vel,
            speed: if raw_speed > 0.0 {
                raw_speed
            } else {
                b_vel.length()
            },
            radius: params[p_base + 1].max(0.1),
            ret_grav: params[p_base + 2].max(1.0),
            spin_y,
            bits,
            element: flags_i32[f_base + 2],
            pierce: flags_i32[f_base + 4],
            forecourt_bounces: flags_i32[f_base + 5],
            any_bounce: false,
            last_pierced_cell: -1,
        };

        prev_pos[b] = ball.pos;
        integrate_ball_step(b, &mut ball, dt, cfg, &grid, split_gates, &mut hits);
        scan_lightning_flyby(b, flags_i32[f_base], &ball, &grid, flyby_cooldowns, &mut hits);

        pos[b] = ball.pos;
        vel[b] = ball.vel;
        params[p_base] = ball.speed;
        params[p_base + 2] = ball.ret_grav;
        flags_i32[f_base + 1] = ball.bits;
        flags_i32[f_base + 4] = ball.pierce;
        flags_i32[f_base + 5] = ball.forecourt_bounces;
    }

    hits
}

#[cfg(test)]
mod tests {
    use super::*;

    const VOXEL_SIZE: f32 = 0.46875;
    const APRON_Y: f32 = 0.9375;
    const BALL_RADIUS: f32 = 0.42;
    const DT_120HZ: f32 = 1.0 / 120.0;

    fn make_tier_config(tier: usize) -> BatchWorldConfig {
        let (gw, gh, gd, ox, oz, cmax_y, cmax_z, fc_z, px, pz_min, pz_max) = match tier {
            0 => (64, 32, 80, -15.0, -40.5, 19.0, 10.0, -12.0, 13.8, -11.5, 6.5),
            1 => (80, 48, 96, -18.75, -48.0, 24.0, 10.5, -12.5, 16.2, -12.0, 7.0),
            2 => (96, 48, 112, -22.5, -55.5, 25.0, 11.0, -13.0, 18.0, -12.5, 7.5),
            _ => (96, 48, 128, -22.5, -63.0, 26.0, 11.5, -13.5, 18.5, -13.0, 8.0),
        };
        BatchWorldConfig {
            grid_w: gw,
            grid_h: gh,
            grid_d: gd,
            active_min: Vector3i::new(0, 0, 0),
            active_max: Vector3i::new(gw - 1, gh - 1, gd - 1),
            voxel_size: VOXEL_SIZE,
            origin: Vector3::new(ox, 0.0, oz),
            apron_y: APRON_Y,
            court_min: Vector3::new(ox, 0.0, oz),
            court_max: Vector3::new(-ox, cmax_y, cmax_z),
            player_pos: Vector3::new(0.0, APRON_Y, 3.0),
            return_speed_min: 13.5,
            return_speed_max: 19.0,
            return_gravity: 13.0,
            max_return_yaw_deg: 31.0,
            run_speed: 12.8,
            dash_speed: 26.0,
            forecourt_z: fc_z,
            player_min_x: -px,
            player_max_x: px,
            player_min_z: pz_min,
            player_max_z: pz_max,
        }
    }

    fn grid_idx(cfg: &BatchWorldConfig, x: i32, y: i32, z: i32) -> usize {
        let gw = cfg.grid_w as usize;
        let stride_z = gw * (cfg.grid_h as usize);
        (x as usize) + gw * (y as usize) + stride_z * (z as usize)
    }

    type BallSoaTuple = (Vec<Vector3>, Vec<Vector3>, Vec<Vector3>, Vec<f32>, Vec<i32>);

    fn make_single_ball(
        pos: Vector3,
        vel: Vector3,
        element: i32,
        return_gravity: f32,
    ) -> BallSoaTuple {
        let speed = vel.length();
        (
            vec![pos],
            vec![pos],
            vec![vel],
            vec![speed, BALL_RADIUS, return_gravity, 1.0],
            vec![0, BIT_ACTIVE, element, 0, 0, 0],
        )
    }

    #[test]
    fn fast_ball_anti_tunneling_across_all_tiers_against_thin_wall() {
        for tier in 0..=3 {
            let cfg = make_tier_config(tier);
            let total = (cfg.grid_w * cfg.grid_h * cfg.grid_d) as usize;
            let mut mats = vec![0u8; total];
            let flags_grid = vec![0u8; total];
            let mat_kind = [0u8, 1u8, KIND_INDESTRUCTIBLE];

            let wall_cz = cfg.grid_d / 2;
            let center_cx = cfg.grid_w / 2;
            for cy in 4..(cfg.grid_h - 4) {
                for cx in (center_cx - 12)..(center_cx + 12) {
                    mats[grid_idx(&cfg, cx, cy, wall_cz)] = 2;
                }
            }

            let wall_front_z = cfg.origin.z + (wall_cz + 1) as f32 * cfg.voxel_size;
            let wall_back_z = cfg.origin.z + wall_cz as f32 * cfg.voxel_size;
            let speed = 150.0 * cfg.voxel_size;

            let (mut pos, mut prev_pos, mut vel, mut params, mut flags) = make_single_ball(
                Vector3::new(0.0, 6.5, wall_front_z + 1.5),
                Vector3::new(0.0, 0.0, -speed),
                0,
                cfg.return_gravity,
            );

            let mut flyby_cds = [0.0f32; FLYBY_COOLDOWN_SLOTS];
            let mut saw_voxel_hit = false;
            for _ in 0..8 {
                let hits = step_balls_batch_in_place(
                    &cfg,
                    1.0 / 30.0,
                    &mut pos,
                    &mut prev_pos,
                    &mut vel,
                    &mut params,
                    &mut flags,
                    &mats,
                    &mat_kind,
                    &flags_grid,
                    &[],
                    &mut flyby_cds, &[],
                );
                if hits.hit_type.contains(&HIT_VOXEL) {
                    saw_voxel_hit = true;
                }
                assert!(
                    pos[0].z >= wall_back_z,
                    "tier {tier}: ball tunneled through 1-voxel wall (z={}, back_z={wall_back_z})",
                    pos[0].z
                );
            }
            assert!(saw_voxel_hit, "tier {tier}: fast ball must hit thin wall");
            assert!(
                vel[0].z > 0.0,
                "tier {tier}: fast ball must reflect back toward +Z (vz={})",
                vel[0].z
            );
        }
    }

    #[test]
    fn fat_ray_dda_does_not_tunnel_when_starting_in_forecourt_outside_grid() {
        let cfg = make_tier_config(2);
        let total = (cfg.grid_w * cfg.grid_h * cfg.grid_d) as usize;
        let mut mats = vec![0u8; total];
        let flags_grid = vec![0u8; total];
        let mat_kind = [0u8, 1u8, KIND_INDESTRUCTIBLE];

        let wall_cz = 95;
        for cy in 2..36 {
            for cx in 24..72 {
                mats[grid_idx(&cfg, cx, cy, wall_cz)] = 2;
            }
        }
        let wall_back_z = cfg.origin.z + wall_cz as f32 * cfg.voxel_size;

        let (mut pos, mut prev_pos, mut vel, mut params, mut flags) = make_single_ball(
            Vector3::new(-4.0, 5.0, 8.5),
            Vector3::new(14.0, 6.0, -90.0),
            0,
            cfg.return_gravity,
        );

        let mut flyby_cds = [0.0f32; FLYBY_COOLDOWN_SLOTS];
        let hits = step_balls_batch_in_place(
            &cfg,
            0.25,
            &mut pos,
            &mut prev_pos,
            &mut vel,
            &mut params,
            &mut flags,
            &mats,
            &mat_kind,
            &flags_grid,
            &[],
            &mut flyby_cds, &[],
        );

        assert!(
            hits.hit_type.contains(&HIT_VOXEL),
            "fat-ray DDA starting outside grid must hit the thin wall"
        );
        assert!(
            pos[0].z >= wall_back_z,
            "fat-ray DDA tunneled through thin wall (z={}, back_z={wall_back_z})",
            pos[0].z
        );
        assert!(vel[0].z > 0.0, "ball must bounce back toward +Z");
    }

    #[test]
    fn ghost_edge_normal_suppression_prevents_internal_seam_deflection() {
        let cfg = make_tier_config(2);
        let total = (cfg.grid_w * cfg.grid_h * cfg.grid_d) as usize;
        let mut mats = vec![0u8; total];
        let flags_grid = vec![0u8; total];
        let mat_kind = [0u8, 1u8, KIND_INDESTRUCTIBLE];

        let wall_cx = 30;
        for cz in 30..80 {
            for cy in 4..20 {
                mats[grid_idx(&cfg, wall_cx, cy, cz)] = 2;
            }
        }

        let wall_face_x = cfg.origin.x + (wall_cx + 1) as f32 * cfg.voxel_size;
        let start_z = cfg.origin.z + 75.0 * cfg.voxel_size;

        let (mut pos, mut prev_pos, mut vel, mut params, mut flags) = make_single_ball(
            Vector3::new(wall_face_x + BALL_RADIUS + 0.05, 5.5, start_z),
            Vector3::new(-2.0, 0.0, -28.0),
            0,
            cfg.return_gravity,
        );

        let mut flyby_cds = [0.0f32; FLYBY_COOLDOWN_SLOTS];
        let mut voxel_normals = Vec::new();
        for _ in 0..25 {
            let hits = step_balls_batch_in_place(
                &cfg,
                DT_120HZ,
                &mut pos,
                &mut prev_pos,
                &mut vel,
                &mut params,
                &mut flags,
                &mats,
                &mat_kind,
                &flags_grid,
                &[],
                &mut flyby_cds, &[],
            );
            for (i, &ht) in hits.hit_type.iter().enumerate() {
                if ht == HIT_VOXEL {
                    voxel_normals.push(hits.hit_normal[i]);
                }
            }
        }

        assert!(
            !voxel_normals.is_empty(),
            "grazing ball must strike the coplanar wall"
        );
        for n in &voxel_normals {
            assert!(
                (n.x - 1.0).abs() < 1e-4 && n.y.abs() < 1e-4 && n.z.abs() < 1e-4,
                "ghost-edge seam deflection detected: expected (+1, 0, 0), got {n:?}"
            );
        }
        assert!(
            vel[0].z < 0.0 && vel[0].x > 0.0,
            "ball should keep outbound -Z travel and bounce +X off flat wall (vel={:?})",
            vel[0]
        );
    }

    #[test]
    fn mid_corridor_split_gate_swept_crossing_emits_gate_id_once_per_outbound() {
        let cfg = make_tier_config(2);
        let total = (cfg.grid_w * cfg.grid_h * cfg.grid_d) as usize;
        let mats = vec![0u8; total];
        let flags_grid = vec![0u8; total];
        let mat_kind = [0u8, 1u8];

        let expected_gate_id = 42;
        let split_gates = [
            0.0f32,
            5.0,
            -14.0,
            3.0,
            3.0,
            0.5,
            2.0,
            expected_gate_id as f32,
        ];

        let (mut pos, mut prev_pos, mut vel, mut params, mut flags) = make_single_ball(
            Vector3::new(0.0, 5.0, -12.0),
            Vector3::new(0.0, 0.0, -32.0),
            0,
            cfg.return_gravity,
        );

        let mut flyby_cds = [0.0f32; FLYBY_COOLDOWN_SLOTS];
        let mut split_events = Vec::new();
        for _ in 0..20 {
            let hits = step_balls_batch_in_place(
                &cfg,
                DT_120HZ,
                &mut pos,
                &mut prev_pos,
                &mut vel,
                &mut params,
                &mut flags,
                &mats,
                &mat_kind,
                &flags_grid,
                &split_gates,
                &mut flyby_cds, &[],
            );
            for (i, &ht) in hits.hit_type.iter().enumerate() {
                if ht == HIT_SPLIT_GATE {
                    split_events.push((hits.hit_extra_i32[i], hits.hit_pos[i]));
                }
            }
        }

        assert_eq!(
            split_events.len(),
            1,
            "ball crossing split gate outbound must trigger exactly once"
        );
        assert_eq!(split_events[0].0, expected_gate_id);
        let split_gen = (flags[1] & SPLIT_GEN_MASK) >> SPLIT_GEN_SHIFT;
        assert_eq!(split_gen, 1, "split_gen flag must increment to 1 after crossing");
    }

    #[test]
    fn forecourt_one_hop_calibrated_bounce_then_second_bounce_miss() {
        let cfg = make_tier_config(2);
        let total = (cfg.grid_w * cfg.grid_h * cfg.grid_d) as usize;
        let mats = vec![0u8; total];
        let flags_grid = vec![0u8; total];
        let mat_kind = [0u8, 1u8];

        let (mut pos, mut prev_pos, mut vel, mut params, mut flags) = make_single_ball(
            Vector3::new(0.0, 2.0, -2.5),
            Vector3::new(0.0, -8.5, 13.5),
            0,
            cfg.return_gravity,
        );

        let mut flyby_cds = [0.0f32; FLYBY_COOLDOWN_SLOTS];
        let mut hop_y_after_bounce = None;
        let mut hop_vy = 0.0f32;
        let mut hop_grav = 0.0f32;
        for _ in 0..40 {
            let hits = step_balls_batch_in_place(
                &cfg,
                DT_120HZ,
                &mut pos,
                &mut prev_pos,
                &mut vel,
                &mut params,
                &mut flags,
                &mats,
                &mat_kind,
                &flags_grid,
                &[],
                &mut flyby_cds, &[],
            );
            if hits.hit_type.contains(&HIT_FORECOURT_HOP) {
                assert!(
                    !hits.hit_type.contains(&HIT_WALL),
                    "forecourt hop should not also emit a duplicate HIT_WALL event"
                );
                hop_y_after_bounce = Some(pos[0].y);
                hop_vy = vel[0].y;
                hop_grav = params[2];
                break;
            }
        }

        let hop_y = hop_y_after_bounce.expect("first forecourt landing must emit HIT_FORECOURT_HOP");
        assert_eq!(flags[5], 1, "forecourt_bounces must equal 1 after first hop");
        assert_ne!(flags[1] & BIT_ACTIVE, 0, "ball must remain active after first hop");

        let apex = hop_y + (hop_vy * hop_vy) / (2.0 * hop_grav);
        assert!(
            (FORECOURT_HOP_APEX_MIN - 0.05..=FORECOURT_HOP_APEX_MAX + 0.05).contains(&apex),
            "1-hop calibrated apex {apex:.3} outside [{FORECOURT_HOP_APEX_MIN}, {FORECOURT_HOP_APEX_MAX}]"
        );

        pos[0] = Vector3::new(0.0, 1.9, 0.5);
        prev_pos[0] = pos[0];
        vel[0] = Vector3::new(0.0, -10.0, 14.0);
        params[0] = vel[0].length();

        let mut saw_double_bounce_miss = false;
        for _ in 0..45 {
            let hits = step_balls_batch_in_place(
                &cfg,
                DT_120HZ,
                &mut pos,
                &mut prev_pos,
                &mut vel,
                &mut params,
                &mut flags,
                &mats,
                &mat_kind,
                &flags_grid,
                &[],
                &mut flyby_cds, &[],
            );
            for (i, &ht) in hits.hit_type.iter().enumerate() {
                if ht == HIT_MISS && hits.hit_extra_i32[i] == 1 {
                    saw_double_bounce_miss = true;
                }
            }
            if saw_double_bounce_miss {
                break;
            }
        }

        assert!(
            saw_double_bounce_miss,
            "second forecourt bounce must emit HIT_MISS (extra=1)"
        );
        assert_eq!(
            flags[1] & BIT_ACTIVE,
            0,
            "ball must deactivate after double-bounce miss"
        );
    }

    #[test]
    fn apex_bounded_return_corridor_high_backwall_and_frost_cryo_brake_parity() {
        for tier in 0..=3 {
            let cfg = make_tier_config(tier);
            let total = (cfg.grid_w * cfg.grid_h * cfg.grid_d) as usize;
            let mats = vec![0u8; total];
            let flags_grid = vec![0u8; total];
            let mat_kind = [0u8, 1u8];

            let z_strike = (cfg.player_pos.z - 0.85)
                .clamp(cfg.player_min_z + 1.0, cfg.player_max_z - 1.0);

            let simulate_return = |element: i32| -> (f32, f32, f32) {
                let start_z = cfg.court_min.z + BALL_RADIUS + 0.5;
                let (mut pos, mut prev_pos, mut vel, mut params, mut flags) = make_single_ball(
                    Vector3::new(0.0, 18.0, start_z),
                    Vector3::new(0.0, 0.0, -30.0),
                    element,
                    cfg.return_gravity,
                );

                let mut flyby_cds = [0.0f32; FLYBY_COOLDOWN_SLOTS];
                let mut max_y = 0.0f32;
                let mut arrival_y = None;
                let mut arrival_ticks = 0u32;
                for tick in 1..=900 {
                    let _ = step_balls_batch_in_place(
                        &cfg,
                        DT_120HZ,
                        &mut pos,
                        &mut prev_pos,
                        &mut vel,
                        &mut params,
                        &mut flags,
                        &mats,
                        &mat_kind,
                        &flags_grid,
                        &[],
                        &mut flyby_cds, &[],
                    );
                    max_y = max_y.max(pos[0].y);
                    if vel[0].z > 0.0 && prev_pos[0].z < z_strike && pos[0].z >= z_strike {
                        let frac = ((z_strike - prev_pos[0].z) / (pos[0].z - prev_pos[0].z))
                            .clamp(0.0, 1.0);
                        arrival_y = Some(prev_pos[0].y + (pos[0].y - prev_pos[0].y) * frac);
                        arrival_ticks = tick;
                        break;
                    }
                }
                let ay = arrival_y.unwrap_or_else(|| {
                    panic!(
                        "tier {tier} elem {element}: high return never reached strike plane z={z_strike}"
                    )
                });
                (ay, max_y, arrival_ticks as f32 * DT_120HZ)
            };

            let (normal_y, normal_max_y, normal_t) = simulate_return(0);
            let (frost_y, frost_max_y, frost_t) = simulate_return(ELEM_FROST);

            assert!(
                (RETURN_TARGET_Y_MIN - 0.15..=RETURN_TARGET_Y_MAX + 0.15).contains(&normal_y),
                "tier {tier}: high Y=18 normal return arrived at y={normal_y:.3}, outside [1.55, 2.95]"
            );
            assert!(
                normal_max_y < cfg.court_max.y - BALL_RADIUS + 0.01,
                "tier {tier}: normal return clipped ceiling (max_y={normal_max_y:.3}, cmax_y={})",
                cfg.court_max.y
            );
            assert!(
                (RETURN_TARGET_Y_MIN - 0.15..=RETURN_TARGET_Y_MAX + 0.15).contains(&frost_y),
                "tier {tier}: high Y=18 Frost return arrived at y={frost_y:.3}, outside [1.55, 2.95]"
            );
            assert!(
                (frost_y - normal_y).abs() < 0.08,
                "tier {tier}: Frost 0.82x Cryo-Brake broke parabolic parity (normal_y={normal_y:.3}, frost_y={frost_y:.3})"
            );
            assert!(
                frost_max_y < cfg.court_max.y - BALL_RADIUS + 0.01,
                "tier {tier}: Frost return clipped ceiling"
            );
            let time_ratio = normal_t / frost_t;
            assert!(
                (time_ratio - FROST_CRYO_BRAKE_MULT).abs() < 0.04,
                "tier {tier}: Frost return flight time ratio {time_ratio:.3} should match ~{FROST_CRYO_BRAKE_MULT}"
            );
        }
    }

    #[test]
    fn returning_ball_sub_bounce_does_not_double_apply_gravity() {
        let cfg = make_tier_config(2);
        let total = (cfg.grid_w * cfg.grid_h * cfg.grid_d) as usize;
        let mats = vec![0u8; total];
        let flags_grid = vec![0u8; total];
        let mat_kind = [0u8, 1u8];

        // Returning ball in the forecourt glancing off the right court wall mid-tick.
        let dt = 0.05;
        let g = 13.0;
        let start_vy = 4.0;
        let (mut pos, mut prev_pos, mut vel, mut params, mut flags) = make_single_ball(
            Vector3::new(cfg.court_max.x - BALL_RADIUS - 0.15, 6.0, -5.0),
            Vector3::new(10.0, start_vy, 12.0),
            0,
            g,
        );

        let mut flyby_cds = [0.0f32; FLYBY_COOLDOWN_SLOTS];
        let hits = step_balls_batch_in_place(
            &cfg,
            dt,
            &mut pos,
            &mut prev_pos,
            &mut vel,
            &mut params,
            &mut flags,
            &mats,
            &mat_kind,
            &flags_grid,
            &[],
            &mut flyby_cds, &[],
        );

        assert!(hits.hit_type.contains(&HIT_WALL));
        assert!(vel[0].x < 0.0, "ball must bounce off right court wall");
        let expected_vy = start_vy - g * dt;
        assert!(
            (vel[0].y - expected_vy).abs() < 1e-3,
            "returning sub-bounce double-applied gravity: got vy={}, expected {expected_vy}",
            vel[0].y
        );
    }

    #[test]
    fn poison_element_propagates_cleanly_and_preserves_split_gen() {
        let cfg = make_tier_config(2);
        let total = (cfg.grid_w * cfg.grid_h * cfg.grid_d) as usize;
        let mut mats = vec![0u8; total];
        let mut flags_grid = vec![0u8; total];
        let mat_kind = [0u8, 1u8];

        // Place a shielded destructible wall at cz = 70 directly ahead of the ball.
        let wall_cz = 70;
        let center_cx = cfg.grid_w / 2;
        for cy in 8..16 {
            for cx in (center_cx - 4)..(center_cx + 4) {
                let idx = grid_idx(&cfg, cx, cy, wall_cz);
                mats[idx] = 1;
                flags_grid[idx] = FLAG_SHIELDED;
            }
        }

        // Split gate between spawn and wall.
        let wall_front_z = cfg.origin.z + (wall_cz + 1) as f32 * cfg.voxel_size;
        let split_gates = [0.0f32, 5.5, wall_front_z + 2.5, 3.0, 3.0, 0.5, 2.0, 7.0];

        let (mut pos, mut prev_pos, mut vel, mut params, mut flags) = make_single_ball(
            Vector3::new(0.0, 5.5, wall_front_z + 4.0),
            Vector3::new(0.0, 0.0, -28.0),
            ELEM_POISON,
            cfg.return_gravity,
        );
        // Give 1 pierce charge: Poison must NOT pierce shielded bricks (only Lightning does).
        flags[4] = 1;

        let mut flyby_cds = [0.0f32; FLYBY_COOLDOWN_SLOTS];
        let mut saw_split = false;
        let mut saw_voxel_bounce = false;
        let mut split_gen_during_outbound = 0;

        for _ in 0..40 {
            let hits = step_balls_batch_in_place(
                &cfg,
                DT_120HZ,
                &mut pos,
                &mut prev_pos,
                &mut vel,
                &mut params,
                &mut flags,
                &mats,
                &mat_kind,
                &flags_grid,
                &split_gates,
                &mut flyby_cds, &[],
            );
            assert!(
                !hits.hit_type.contains(&HIT_LIGHTNING_FLYBY),
                "ELEM_POISON must never emit HIT_LIGHTNING_FLYBY"
            );
            if hits.hit_type.contains(&HIT_SPLIT_GATE) {
                saw_split = true;
                split_gen_during_outbound = (flags[1] & SPLIT_GEN_MASK) >> SPLIT_GEN_SHIFT;
            }
            if hits.hit_type.contains(&HIT_VOXEL) {
                saw_voxel_bounce = true;
                break;
            }
        }

        assert!(saw_split, "Poison ball must cross split gate cleanly");
        assert_eq!(
            split_gen_during_outbound, 1,
            "Poison ball must preserve SPLIT_GEN_MASK == 1 during outbound flight"
        );
        assert!(saw_voxel_bounce, "Poison ball must strike shielded wall");
        assert_eq!(flags[2], ELEM_POISON, "ELEM_POISON must remain intact");
        assert_eq!(
            flags[4], 1,
            "Poison ball must bounce off shielded voxel without consuming pierce"
        );
        assert!(vel[0].z > 0.0, "Poison ball must reflect back toward +Z");
        assert_eq!(
            (flags[1] & SPLIT_GEN_MASK) >> SPLIT_GEN_SHIFT,
            0,
            "return bounce must reset SPLIT_GEN_MASK to 0"
        );

        // Verify Poison does NOT get Frost Cryo-Brake (0.82x) slowdown on return.
        let z_before = pos[0].z;
        let vz_before = vel[0].z;
        let _ = step_balls_batch_in_place(
            &cfg,
            DT_120HZ,
            &mut pos,
            &mut prev_pos,
            &mut vel,
            &mut params,
            &mut flags,
            &mats,
            &mat_kind,
            &flags_grid,
            &[],
            &mut flyby_cds, &[],
        );
        let dz = pos[0].z - z_before;
        assert!(
            (dz - vz_before * DT_120HZ).abs() < 1e-4,
            "ELEM_POISON return must use full dt (not Frost 0.82x): dz={dz}, expected={}",
            vz_before * DT_120HZ
        );
    }

    #[test]
    fn lightning_flyby_emits_closest_non_bedrock_voxel_and_throttles_cooldown() {
        let cfg = make_tier_config(2);
        let total = (cfg.grid_w * cfg.grid_h * cfg.grid_d) as usize;
        let mut mats = vec![0u8; total];
        let flags_grid = vec![0u8; total];
        // mat 1 = STANDARD (destructible), mat 2 = INDESTRUCTIBLE (bedrock/obsidian)
        let mat_kind = [0u8, 1u8, KIND_INDESTRUCTIBLE];

        // Ball flies straight along X = 0 (center_cx = 48), Y = 5.5 (cy ~ 11), Z moving -Z.
        // Place an INDESTRUCTIBLE voxel closer to the ball (cx = 49, cy = 11, cz = 70 -> ~0.7 u away)
        // and two STANDARD voxels nearby:
        //   - closer destructible: (cx = 50, cy = 11, cz = 70 -> ~1.17 u away)
        //   - farther destructible: (cx = 51, cy = 11, cz = 70 -> ~1.64 u away)
        // Also place a y=0 bedrock floor cell right underneath (should be ignored).
        let center_cx = cfg.grid_w / 2;
        let target_cy = 11;
        let target_cz = 70;
        mats[grid_idx(&cfg, center_cx, 0, target_cz)] = 1;
        mats[grid_idx(&cfg, center_cx + 1, target_cy, target_cz)] = 2;
        mats[grid_idx(&cfg, center_cx + 2, target_cy, target_cz)] = 1;
        mats[grid_idx(&cfg, center_cx + 3, target_cy, target_cz)] = 1;
        // Second target further along -Z so we can verify re-trigger after 0.09s cooldown.
        let second_cz = 62;
        mats[grid_idx(&cfg, center_cx + 2, target_cy, second_cz)] = 1;

        let start_z = cfg.origin.z + (target_cz as f32 + 1.2) * cfg.voxel_size;
        let start_y = cfg.origin.y + (target_cy as f32 + 0.5) * cfg.voxel_size;
        let (mut pos, mut prev_pos, mut vel, mut params, mut flags) = make_single_ball(
            Vector3::new(0.0, start_y, start_z),
            Vector3::new(0.0, 0.0, -30.0),
            ELEM_LIGHTNING,
            cfg.return_gravity,
        );
        flags[0] = 5; // stable ball_id

        let mut flyby_cds = [0.0f32; FLYBY_COOLDOWN_SLOTS];
        let mut flyby_ticks = Vec::new();
        let mut first_cell = -1i32;
        let mut first_pos = Vector3::ZERO;
        let mut first_extra = 0i32;

        for tick in 0..16 {
            let hits = step_balls_batch_in_place(
                &cfg,
                DT_120HZ,
                &mut pos,
                &mut prev_pos,
                &mut vel,
                &mut params,
                &mut flags,
                &mats,
                &mat_kind,
                &flags_grid,
                &[],
                &mut flyby_cds, &[],
            );
            assert!(
                !hits.hit_type.contains(&HIT_VOXEL),
                "fly-by ball must not collide or get blocked by adjacent voxels"
            );
            for (i, &ht) in hits.hit_type.iter().enumerate() {
                if ht == HIT_LIGHTNING_FLYBY {
                    flyby_ticks.push(tick);
                    if first_cell < 0 {
                        first_cell = hits.hit_cell_idx[i];
                        first_pos = hits.hit_pos[i];
                        first_extra = hits.hit_extra_i32[i];
                    }
                }
            }
        }

        let expected_cell = grid_idx(&cfg, center_cx + 2, target_cy, target_cz) as i32;
        assert_eq!(
            first_cell, expected_cell,
            "fly-by must pick closest solid non-bedrock destructible voxel"
        );
        let expected_world = cfg.origin
            + Vector3::new(
                (center_cx + 2) as f32 + 0.5,
                target_cy as f32 + 0.5,
                target_cz as f32 + 0.5,
            ) * cfg.voxel_size;
        assert!(
            (first_pos - expected_world).length() < 1e-4,
            "fly-by hit_pos must equal target voxel world center (got {first_pos:?}, expected {expected_world:?})"
        );
        let dec_cx = first_extra & 0xFF;
        let dec_cy = (first_extra >> 8) & 0xFF;
        let dec_cz = (first_extra >> 16) & 0xFF;
        assert_eq!(
            (dec_cx, dec_cy, dec_cz),
            (center_cx + 2, target_cy, target_cz),
            "hit_extra_i32 must pack (cx, cy, cz) cleanly"
        );
        assert!(
            vel[0].z < -29.0,
            "fly-by shock must never deflect or slow the Lightning ball (vel={:?})",
            vel[0]
        );
        assert!(
            flyby_ticks.len() >= 2,
            "expected a second fly-by arc after 0.09s cooldown elapsed, got ticks {flyby_ticks:?}"
        );
        let tick_gap = flyby_ticks[1] - flyby_ticks[0];
        let elapsed = tick_gap as f32 * DT_120HZ;
        assert!(
            elapsed >= LIGHTNING_FLYBY_COOLDOWN - 1e-4,
            "fly-by arcs violated 0.09s cooldown throttle: elapsed={elapsed:.4}s (ticks {flyby_ticks:?})"
        );
    }

    #[test]
    fn lightning_flyby_ignores_non_lightning_elements_and_out_of_range_voxels() {
        let cfg = make_tier_config(2);
        let total = (cfg.grid_w * cfg.grid_h * cfg.grid_d) as usize;
        let mut mats = vec![0u8; total];
        let flags_grid = vec![0u8; total];
        let mat_kind = [0u8, 1u8];

        let center_cx = cfg.grid_w / 2;
        let target_cy = 11;
        let target_cz = 70;
        mats[grid_idx(&cfg, center_cx + 2, target_cy, target_cz)] = 1;

        let start_z = cfg.origin.z + (target_cz as f32 + 0.5) * cfg.voxel_size;
        let start_y = cfg.origin.y + (target_cy as f32 + 0.5) * cfg.voxel_size;

        // Non-Lightning elements within 1.85 u must NEVER emit HIT_LIGHTNING_FLYBY.
        for elem in [0, 1, ELEM_FROST, ELEM_POISON] {
            let (mut pos, mut prev_pos, mut vel, mut params, mut flags) = make_single_ball(
                Vector3::new(0.0, start_y, start_z),
                Vector3::new(0.0, 0.0, -24.0),
                elem,
                cfg.return_gravity,
            );
            let mut flyby_cds = [0.0f32; FLYBY_COOLDOWN_SLOTS];
            let hits = step_balls_batch_in_place(
                &cfg,
                DT_120HZ,
                &mut pos,
                &mut prev_pos,
                &mut vel,
                &mut params,
                &mut flags,
                &mats,
                &mat_kind,
                &flags_grid,
                &[],
                &mut flyby_cds, &[],
            );
            assert!(
                !hits.hit_type.contains(&HIT_LIGHTNING_FLYBY),
                "element {elem} must not emit HIT_LIGHTNING_FLYBY"
            );
        }

        // Lightning ball > 1.85 u away (x = -3.0 vs voxel at x ~ +1.17 -> dist ~ 4.17 u) must NOT emit.
        let (mut pos, mut prev_pos, mut vel, mut params, mut flags) = make_single_ball(
            Vector3::new(-3.0, start_y, start_z),
            Vector3::new(0.0, 0.0, -24.0),
            ELEM_LIGHTNING,
            cfg.return_gravity,
        );
        let mut flyby_cds = [0.0f32; FLYBY_COOLDOWN_SLOTS];
        let hits = step_balls_batch_in_place(
            &cfg,
            DT_120HZ,
            &mut pos,
            &mut prev_pos,
            &mut vel,
            &mut params,
            &mut flags,
            &mats,
            &mat_kind,
            &flags_grid,
            &[],
            &mut flyby_cds, &[],
        );
        assert!(
            !hits.hit_type.contains(&HIT_LIGHTNING_FLYBY),
            "Lightning ball outside 1.85u proximity shell must not emit HIT_LIGHTNING_FLYBY"
        );
    }

    #[test]
    fn magnus_spin_curves_ball_laterally_while_preserving_speed_and_return_apex() {
        let cfg = make_tier_config(2);
        let total = (cfg.grid_w * cfg.grid_h * cfg.grid_d) as usize;
        let mats = vec![0u8; total];
        let flags_grid = vec![0u8; total];
        let mat_kind = [0u8, 1u8];

        let target_speed = 30.0f32;
        let spin_y = 6.0f32;
        let spins = [spin_y];

        // 1. Outbound curveball: vel.x curves +X while scalar speed stays strictly == 30.0.
        let (mut pos, mut prev_pos, mut vel, mut params, mut flags) = make_single_ball(
            Vector3::new(0.0, 6.0, -10.0),
            Vector3::new(0.0, 0.0, -target_speed),
            0,
            cfg.return_gravity,
        );
        let mut flyby_cds = [0.0f32; FLYBY_COOLDOWN_SLOTS];
        for _ in 0..60 {
            let _ = step_balls_batch_in_place(
                &cfg,
                DT_120HZ,
                &mut pos,
                &mut prev_pos,
                &mut vel,
                &mut params,
                &mut flags,
                &mats,
                &mat_kind,
                &flags_grid,
                &[],
                &mut flyby_cds,
                &spins,
            );
            assert!(
                (vel[0].length() - target_speed).abs() < 1e-2,
                "outbound Magnus curve must preserve scalar speed {target_speed}, got {}",
                vel[0].length()
            );
        }
        assert!(
            vel[0].x > 2.0 && pos[0].x > 0.5,
            "positive spin_y must curve ball +X (vx={}, x={})",
            vel[0].x,
            pos[0].x
        );

        // 2. High back-wall return with spin_y active must still respect return-apex safety [1.55, 2.95].
        let z_strike = (cfg.player_pos.z - 0.85)
            .clamp(cfg.player_min_z + 1.0, cfg.player_max_z - 1.0);
        let start_z = cfg.court_min.z + BALL_RADIUS + 0.5;
        let (mut rpos, mut rprev, mut rvel, mut rparams, mut rflags) = make_single_ball(
            Vector3::new(0.0, 16.0, start_z),
            Vector3::new(0.0, 0.0, -30.0),
            0,
            cfg.return_gravity,
        );
        let mut rfly = [0.0f32; FLYBY_COOLDOWN_SLOTS];
        let mut arrival_y = None;
        for _ in 0..900 {
            let _ = step_balls_batch_in_place(
                &cfg,
                DT_120HZ,
                &mut rpos,
                &mut rprev,
                &mut rvel,
                &mut rparams,
                &mut rflags,
                &mats,
                &mat_kind,
                &flags_grid,
                &[],
                &mut rfly,
                &spins,
            );
            if rvel[0].z > 0.0 && rprev[0].z < z_strike && rpos[0].z >= z_strike {
                let frac =
                    ((z_strike - rprev[0].z) / (rpos[0].z - rprev[0].z)).clamp(0.0, 1.0);
                arrival_y = Some(rprev[0].y + (rpos[0].y - rprev[0].y) * frac);
                break;
            }
        }
        let ay = arrival_y.expect("spun return ball must reach strike plane");
        assert!(
            (RETURN_TARGET_Y_MIN - 0.15..=RETURN_TARGET_Y_MAX + 0.15).contains(&ay),
            "spun return violated return-apex corridor [1.55, 2.95]: got y={ay:.3}"
        );
    }

    #[test]
    fn speed_armor_deflects_slow_ball_and_breaks_on_high_speed_impact() {
        let cfg = make_tier_config(2);
        let total = (cfg.grid_w * cfg.grid_h * cfg.grid_d) as usize;
        let mut mats = vec![0u8; total];
        let flags_grid = vec![0u8; total];
        // mat 1 = KIND_SPEED_ARMOR (16)
        let mat_kind = [0u8, KIND_SPEED_ARMOR];

        let wall_cz = 70;
        let center_cx = cfg.grid_w / 2;
        for cy in 8..16 {
            for cx in (center_cx - 4)..(center_cx + 4) {
                mats[grid_idx(&cfg, cx, cy, wall_cz)] = 1;
            }
        }
        let wall_front_z = cfg.origin.z + (wall_cz + 1) as f32 * cfg.voxel_size;

        // 1. Slow ball (< 34.0 u/s) must bounce + emit HIT_SPEED_DEFLECT (8), NEVER HIT_VOXEL (2),
        //    and must not pierce even with pierce charges!
        let (mut pos, mut prev_pos, mut vel, mut params, mut flags) = make_single_ball(
            Vector3::new(0.0, 5.5, wall_front_z + 0.8),
            Vector3::new(0.0, 0.0, -26.0),
            0,
            cfg.return_gravity,
        );
        flags[4] = 2; // pierce charges must be ignored on slow speed-armor deflect
        let mut flyby_cds = [0.0f32; FLYBY_COOLDOWN_SLOTS];
        let mut saw_deflect = false;
        let mut saw_voxel = false;
        for _ in 0..10 {
            let hits = step_balls_batch_in_place(
                &cfg,
                DT_120HZ,
                &mut pos,
                &mut prev_pos,
                &mut vel,
                &mut params,
                &mut flags,
                &mats,
                &mat_kind,
                &flags_grid,
                &[],
                &mut flyby_cds,
                &[],
            );
            if hits.hit_type.contains(&HIT_SPEED_DEFLECT) {
                saw_deflect = true;
            }
            if hits.hit_type.contains(&HIT_VOXEL) {
                saw_voxel = true;
            }
        }
        assert!(saw_deflect, "slow ball (<34 u/s) must emit HIT_SPEED_DEFLECT (8)");
        assert!(!saw_voxel, "slow ball must not emit damaging HIT_VOXEL on Speed-Armor");
        assert!(vel[0].z > 0.0, "slow ball must bounce back +Z off Speed-Armor");
        assert_eq!(flags[4], 2, "slow deflect must not consume pierce charges");

        // 2. Fast ball (>= 34.0 u/s) must emit HIT_VOXEL (2) and NOT HIT_SPEED_DEFLECT (8).
        let (mut fpos, mut fprev, mut fvel, mut fparams, mut fflags) = make_single_ball(
            Vector3::new(0.0, 5.5, wall_front_z + 0.8),
            Vector3::new(0.0, 0.0, -38.0),
            0,
            cfg.return_gravity,
        );
        let mut ffly = [0.0f32; FLYBY_COOLDOWN_SLOTS];
        let mut fast_saw_voxel = false;
        let mut fast_saw_deflect = false;
        for _ in 0..10 {
            let hits = step_balls_batch_in_place(
                &cfg,
                DT_120HZ,
                &mut fpos,
                &mut fprev,
                &mut fvel,
                &mut fparams,
                &mut fflags,
                &mats,
                &mat_kind,
                &flags_grid,
                &[],
                &mut ffly,
                &[],
            );
            if hits.hit_type.contains(&HIT_VOXEL) {
                fast_saw_voxel = true;
            }
            if hits.hit_type.contains(&HIT_SPEED_DEFLECT) {
                fast_saw_deflect = true;
            }
        }
        assert!(fast_saw_voxel, "fast ball (>=34 u/s) must break Speed-Armor with HIT_VOXEL (2)");
        assert!(!fast_saw_deflect, "fast ball must not emit HIT_SPEED_DEFLECT");
    }

    #[test]
    fn resonance_crystal_shatters_on_slow_hit_and_chimes_on_fast_hit() {
        let cfg = make_tier_config(2);
        let total = (cfg.grid_w * cfg.grid_h * cfg.grid_d) as usize;
        let mut mats = vec![0u8; total];
        let flags_grid = vec![0u8; total];
        // mat 1 = KIND_RESONANCE_CRYSTAL (17)
        let mat_kind = [0u8, KIND_RESONANCE_CRYSTAL];

        let wall_cz = 70;
        let center_cx = cfg.grid_w / 2;
        for cy in 8..16 {
            for cx in (center_cx - 4)..(center_cx + 4) {
                mats[grid_idx(&cfg, cx, cy, wall_cz)] = 1;
            }
        }
        let wall_front_z = cfg.origin.z + (wall_cz + 1) as f32 * cfg.voxel_size;

        // 1. Slow/bunted hit (<= 22.0 u/s) -> emits HIT_RESONANCE_SHATTER (7), not CHIME/VOXEL.
        let (mut spos, mut sprev, mut svel, mut sparams, mut sflags) = make_single_ball(
            Vector3::new(0.0, 5.5, wall_front_z + 0.8),
            Vector3::new(0.0, 0.0, -18.0),
            0,
            cfg.return_gravity,
        );
        let mut sfly = [0.0f32; FLYBY_COOLDOWN_SLOTS];
        let mut saw_shatter = false;
        let mut saw_chime = false;
        let mut saw_voxel = false;
        for _ in 0..12 {
            let hits = step_balls_batch_in_place(
                &cfg,
                DT_120HZ,
                &mut spos,
                &mut sprev,
                &mut svel,
                &mut sparams,
                &mut sflags,
                &mats,
                &mat_kind,
                &flags_grid,
                &[],
                &mut sfly,
                &[],
            );
            if hits.hit_type.contains(&HIT_RESONANCE_SHATTER) {
                saw_shatter = true;
            }
            if hits.hit_type.contains(&HIT_RESONANCE_CHIME) {
                saw_chime = true;
            }
            if hits.hit_type.contains(&HIT_VOXEL) {
                saw_voxel = true;
            }
        }
        assert!(saw_shatter, "slow hit (<=22 u/s) must emit HIT_RESONANCE_SHATTER (7)");
        assert!(!saw_chime && !saw_voxel, "slow hit must emit exclusively HIT_RESONANCE_SHATTER");

        // 2. Fast hit (> 22.0 u/s) -> bounces + emits HIT_RESONANCE_CHIME (9), never SHATTER/VOXEL.
        let (mut fpos, mut fprev, mut fvel, mut fparams, mut fflags) = make_single_ball(
            Vector3::new(0.0, 5.5, wall_front_z + 0.8),
            Vector3::new(0.0, 0.0, -32.0),
            0,
            cfg.return_gravity,
        );
        fflags[4] = 2; // pierce must not bypass fast resonance chime bounce
        let mut ffly = [0.0f32; FLYBY_COOLDOWN_SLOTS];
        let mut fast_saw_chime = false;
        let mut fast_saw_shatter = false;
        let mut fast_saw_voxel = false;
        for _ in 0..10 {
            let hits = step_balls_batch_in_place(
                &cfg,
                DT_120HZ,
                &mut fpos,
                &mut fprev,
                &mut fvel,
                &mut fparams,
                &mut fflags,
                &mats,
                &mat_kind,
                &flags_grid,
                &[],
                &mut ffly,
                &[],
            );
            if hits.hit_type.contains(&HIT_RESONANCE_CHIME) {
                fast_saw_chime = true;
            }
            if hits.hit_type.contains(&HIT_RESONANCE_SHATTER) {
                fast_saw_shatter = true;
            }
            if hits.hit_type.contains(&HIT_VOXEL) {
                fast_saw_voxel = true;
            }
        }
        assert!(fast_saw_chime, "fast hit (>22 u/s) must emit HIT_RESONANCE_CHIME (9)");
        assert!(
            !fast_saw_shatter && !fast_saw_voxel,
            "fast hit must not shatter or damage Resonance Crystal"
        );
        assert!(fvel[0].z > 0.0, "fast hit must bounce back +Z off Resonance Crystal");
        assert_eq!(fflags[4], 2, "fast chime must not consume pierce charges");
    }

    #[test]
    fn lightning_flyby_skips_speed_armor_and_resonance_crystal_bricks() {
        let cfg = make_tier_config(2);
        let total = (cfg.grid_w * cfg.grid_h * cfg.grid_d) as usize;
        let mut mats = vec![0u8; total];
        let flags_grid = vec![0u8; total];
        let mat_kind = [0u8, KIND_SPEED_ARMOR, KIND_RESONANCE_CRYSTAL];

        let center_cx = cfg.grid_w / 2;
        mats[grid_idx(&cfg, center_cx + 2, 11, 70)] = 1;
        mats[grid_idx(&cfg, center_cx - 2, 11, 70)] = 2;

        let start_y = cfg.origin.y + 11.5 * cfg.voxel_size;
        let start_z = cfg.origin.z + 70.5 * cfg.voxel_size;
        let (mut pos, mut prev_pos, mut vel, mut params, mut flags) = make_single_ball(
            Vector3::new(0.0, start_y, start_z),
            Vector3::new(0.0, 0.0, -24.0),
            ELEM_LIGHTNING,
            cfg.return_gravity,
        );
        let mut flyby_cds = [0.0f32; FLYBY_COOLDOWN_SLOTS];
        let hits = step_balls_batch_in_place(
            &cfg,
            DT_120HZ,
            &mut pos,
            &mut prev_pos,
            &mut vel,
            &mut params,
            &mut flags,
            &mats,
            &mat_kind,
            &flags_grid,
            &[],
            &mut flyby_cds,
            &[],
        );
        assert!(
            !hits.hit_type.contains(&HIT_LIGHTNING_FLYBY),
            "fly-by lightning must skip Speed-Armor and Resonance Crystal puzzle bricks"
        );
    }
}
