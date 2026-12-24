//! Native GDExtension kernel for Voxel Slugger.
//!
//! Modules:
//! - `mesher.rs`: `16^3` greedy-meshed `ArrayMesh` chunks up to `96x64x128` (`192` chunks)
//! - `crater.rs`: hardness-weighted jagged crater carving and soot rim painting
//! - `collapse.rs`: 2-tier gravity-biased + bitset structural collapse BFS
//! - `rubble.rs`: 60 Hz terrain-colliding voxel rubble batch simulation
//! - `ball_physics.rs`: 120 Hz batched swept-sphere DDA, return corridor, and split gates

mod ball_physics;
mod collapse;
mod crater;
mod mesher;
mod rubble;

use godot::classes::mesh::ArrayType;
use godot::prelude::*;

use crate::ball_physics::{BatchWorldConfig, FLYBY_COOLDOWN_SLOTS};
use crate::collapse::CollapseWorkspace;
use crate::mesher::{ChunkMeshData, GridView};

struct VoxelKernelExtension;

#[gdextension]
unsafe impl ExtensionLibrary for VoxelKernelExtension {}

/// Native Rust hot kernel instantiated once per `VoxelGrid` (extends `RefCounted`).
#[derive(GodotClass)]
#[class(base = RefCounted)]
pub struct VoxelKernel {
    base: Base<RefCounted>,
    collapse_ws: CollapseWorkspace,
    mat_colors: Vec<Color>,
    mat_max_hp: Vec<u8>,
    mat_style_id: Vec<u8>,
    mat_emissive: Vec<f32>,
    mat_kind: Vec<u8>,
    mat_hardness: Vec<u8>,
    grid_dims: Vector3i,
    active_min_cell: Vector3i,
    active_max_cell: Vector3i,
    world_voxel_size: f32,
    world_origin: Vector3,
    world_apron_y: f32,
    world_court_min: Vector3,
    world_court_max: Vector3,
    flyby_cooldowns: [f32; FLYBY_COOLDOWN_SLOTS],
    ball_spins: Vec<f32>,
}

#[godot_api]
impl IRefCounted for VoxelKernel {
    fn init(base: Base<RefCounted>) -> Self {
        Self {
            base,
            collapse_ws: CollapseWorkspace::default(),
            mat_colors: Vec::new(),
            mat_max_hp: Vec::new(),
            mat_style_id: Vec::new(),
            mat_emissive: Vec::new(),
            mat_kind: Vec::new(),
            mat_hardness: Vec::new(),
            grid_dims: Vector3i::new(64, 40, 96),
            active_min_cell: Vector3i::new(0, 0, 0),
            active_max_cell: Vector3i::new(63, 39, 95),
            world_voxel_size: 0.46875,
            world_origin: Vector3::new(-15.0, 0.0, -48.0),
            world_apron_y: 0.9375,
            world_court_min: Vector3::new(-15.0, 0.0, -48.0),
            world_court_max: Vector3::new(15.0, 20.0, 10.0),
            flyby_cooldowns: [0.0; FLYBY_COOLDOWN_SLOTS],
            ball_spins: Vec::new(),
        }
    }
}

fn mesh_data_to_godot_arrays(mesh: &ChunkMeshData) -> VarArray {
    let mut arrays = VarArray::new();
    if mesh.vertices.is_empty() || mesh.indices.is_empty() {
        return arrays;
    }

    let max_len = ArrayType::MAX.ord() as usize;
    arrays.resize(max_len, &Variant::nil());

    let verts = PackedVector3Array::from(mesh.vertices.as_slice());
    let norms = PackedVector3Array::from(mesh.normals.as_slice());
    let cols = PackedColorArray::from(mesh.colors.as_slice());
    let cust0 = PackedByteArray::from(mesh.custom0.as_slice());
    let idxs = PackedInt32Array::from(mesh.indices.as_slice());

    arrays.set(ArrayType::VERTEX.ord() as usize, &verts.to_variant());
    arrays.set(ArrayType::NORMAL.ord() as usize, &norms.to_variant());
    arrays.set(ArrayType::COLOR.ord() as usize, &cols.to_variant());
    arrays.set(ArrayType::CUSTOM0.ord() as usize, &cust0.to_variant());
    arrays.set(ArrayType::INDEX.ord() as usize, &idxs.to_variant());
    arrays
}

fn get_dict_packed_byte(dict: &VarDictionary, key: &str) -> PackedByteArray {
    dict.get(key)
        .and_then(|v| v.try_to::<PackedByteArray>().ok())
        .unwrap_or_default()
}

fn get_dict_packed_int32(dict: &VarDictionary, key: &str) -> PackedInt32Array {
    dict.get(key)
        .and_then(|v| v.try_to::<PackedInt32Array>().ok())
        .unwrap_or_default()
}

fn get_dict_packed_float32(dict: &VarDictionary, key: &str) -> PackedFloat32Array {
    dict.get(key)
        .and_then(|v| v.try_to::<PackedFloat32Array>().ok())
        .unwrap_or_default()
}

fn get_dict_packed_vec3(dict: &VarDictionary, key: &str) -> PackedVector3Array {
    dict.get(key)
        .and_then(|v| v.try_to::<PackedVector3Array>().ok())
        .unwrap_or_default()
}

fn get_dict_packed_color(dict: &VarDictionary, key: &str) -> PackedColorArray {
    dict.get(key)
        .and_then(|v| v.try_to::<PackedColorArray>().ok())
        .unwrap_or_default()
}

#[godot_api]
impl VoxelKernel {
    /// Diagnostic identifier confirming native Rust kernel version.
    #[func]
    fn get_kernel_version(&self) -> GString {
        GString::from("voxel_kernel_rust_0.3.0")
    }

    /// Configures dynamic grid dimensions up to `96x64x128` (`192` chunks).
    #[func]
    fn set_grid_dims(&mut self, w: i32, h: i32, d: i32) {
        let cw = w.clamp(1, 96);
        let ch = h.clamp(1, 64);
        let cd = d.clamp(1, 128);
        self.grid_dims = Vector3i::new(cw, ch, cd);
        self.active_min_cell = Vector3i::new(0, 0, 0);
        self.active_max_cell = Vector3i::new(cw - 1, ch - 1, cd - 1);
        self.collapse_ws.reserve_grid((cw * ch * cd) as usize);
        self.flyby_cooldowns.fill(0.0);
        self.ball_spins.clear();
    }

    /// Configures active plot sub-window inside the backing grid (`min_c..=max_c`).
    #[func]
    fn set_active_plot_bounds(&mut self, min_c: Vector3i, max_c: Vector3i) {
        let max_w = (self.grid_dims.x - 1).max(0);
        let max_h = (self.grid_dims.y - 1).max(0);
        let max_d = (self.grid_dims.z - 1).max(0);
        let lo = Vector3i::new(
            min_c.x.clamp(0, max_w),
            min_c.y.clamp(0, max_h),
            min_c.z.clamp(0, max_d),
        );
        let hi = Vector3i::new(
            max_c.x.clamp(lo.x, max_w),
            max_c.y.clamp(lo.y, max_h),
            max_c.z.clamp(lo.z, max_d),
        );
        self.active_min_cell = lo;
        self.active_max_cell = hi;
    }

    /// Returns currently configured active plot bounds & grid dimensions.
    #[func]
    fn get_active_plot_bounds(&self) -> VarDictionary {
        let mut d = VarDictionary::new();
        d.set("grid_dims", &self.grid_dims.to_variant());
        d.set("min_cell", &self.active_min_cell.to_variant());
        d.set("max_cell", &self.active_max_cell.to_variant());
        d
    }

    /// Configures world-space scale & bounds (used by mesher, rubble, and batched ball physics).
    #[func]
    fn set_world_bounds(
        &mut self,
        voxel_size: f32,
        origin: Vector3,
        apron_y: f32,
        court_min: Vector3,
        court_max: Vector3,
    ) {
        if voxel_size > 0.01 {
            self.world_voxel_size = voxel_size;
        }
        self.world_origin = origin;
        self.world_apron_y = apron_y;
        self.world_court_min = court_min;
        self.world_court_max = court_max;
        self.flyby_cooldowns.fill(0.0);
        self.ball_spins.clear();
    }

    /// Returns currently configured world scale & bounds.
    #[func]
    fn get_world_bounds(&self) -> VarDictionary {
        let mut d = VarDictionary::new();
        d.set("voxel_size", &self.world_voxel_size.to_variant());
        d.set("origin", &self.world_origin.to_variant());
        d.set("apron_y", &self.world_apron_y.to_variant());
        d.set("court_min", &self.world_court_min.to_variant());
        d.set("court_max", &self.world_court_max.to_variant());
        d
    }

    /// Uploads static 64-entry material palette LUTs once to eliminate per-call FFI overhead.
    #[func]
    fn set_palette_luts(
        &mut self,
        mat_colors: PackedColorArray,
        mat_max_hp: PackedByteArray,
        mat_style_id: PackedByteArray,
        mat_emissive: PackedFloat32Array,
        mat_kind: PackedByteArray,
        mat_hardness: PackedByteArray,
    ) {
        self.mat_colors.clear();
        self.mat_colors.extend_from_slice(mat_colors.as_slice());
        self.mat_max_hp.clear();
        self.mat_max_hp.extend_from_slice(mat_max_hp.as_slice());
        self.mat_style_id.clear();
        self.mat_style_id.extend_from_slice(mat_style_id.as_slice());
        self.mat_emissive.clear();
        self.mat_emissive.extend_from_slice(mat_emissive.as_slice());
        self.mat_kind.clear();
        self.mat_kind.extend_from_slice(mat_kind.as_slice());
        self.mat_hardness.clear();
        self.mat_hardness.extend_from_slice(mat_hardness.as_slice());
    }

    /// Builds greedy-meshed `ArrayMesh` surface arrays for chunk `chunk_xyz`.
    #[allow(clippy::too_many_arguments)]
    #[func]
    fn build_chunk_mesh_arrays(
        &self,
        chunk_xyz: Vector3i,
        grid_dims: Vector3i,
        voxel_size: f32,
        materials: PackedByteArray,
        hp: PackedByteArray,
        soot: PackedByteArray,
        flags: PackedByteArray,
        elem_status: PackedByteArray,
    ) -> VarArray {
        if chunk_xyz.x < 0
            || chunk_xyz.y < 0
            || chunk_xyz.z < 0
            || grid_dims.x <= 0
            || grid_dims.y <= 0
            || grid_dims.z <= 0
        {
            return VarArray::new();
        }
        let eff_vs = if voxel_size > 0.01 {
            voxel_size
        } else {
            self.world_voxel_size
        };
        let view = GridView {
            width: grid_dims.x as usize,
            height: grid_dims.y as usize,
            depth: grid_dims.z as usize,
            voxel_size: eff_vs,
            materials: materials.as_slice(),
            hp: hp.as_slice(),
            soot: soot.as_slice(),
            flags: flags.as_slice(),
            elem_status: elem_status.as_slice(),
            mat_colors: &self.mat_colors,
            mat_max_hp: &self.mat_max_hp,
            mat_style_id: &self.mat_style_id,
            mat_emissive: &self.mat_emissive,
        };
        let mesh = mesher::build_chunk_mesh(
            &view,
            chunk_xyz.x as usize,
            chunk_xyz.y as usize,
            chunk_xyz.z as usize,
        );
        mesh_data_to_godot_arrays(&mesh)
    }

    /// Builds a face-culled, COM-centered `ArrayMesh` for a detached falling island.
    #[allow(clippy::too_many_arguments)]
    #[func]
    fn build_island_mesh_arrays(
        &self,
        cells: PackedInt32Array,
        com_grid_space: Vector3,
        grid_dims: Vector3i,
        voxel_size: f32,
        materials: PackedByteArray,
        hp: PackedByteArray,
        soot: PackedByteArray,
        flags: PackedByteArray,
        elem_status: PackedByteArray,
    ) -> VarArray {
        if grid_dims.x <= 0 || grid_dims.y <= 0 || grid_dims.z <= 0 {
            return VarArray::new();
        }
        let eff_vs = if voxel_size > 0.01 {
            voxel_size
        } else {
            self.world_voxel_size
        };
        let view = GridView {
            width: grid_dims.x as usize,
            height: grid_dims.y as usize,
            depth: grid_dims.z as usize,
            voxel_size: eff_vs,
            materials: materials.as_slice(),
            hp: hp.as_slice(),
            soot: soot.as_slice(),
            flags: flags.as_slice(),
            elem_status: elem_status.as_slice(),
            mat_colors: &self.mat_colors,
            mat_max_hp: &self.mat_max_hp,
            mat_style_id: &self.mat_style_id,
            mat_emissive: &self.mat_emissive,
        };
        let mesh = mesher::build_island_mesh(cells.as_slice(), &view, com_grid_space);
        mesh_data_to_godot_arrays(&mesh)
    }

    /// Carves a jagged, hardness-aware crater and paints charred soot rim (0..=3).
    #[allow(clippy::too_many_arguments)]
    #[func]
    fn carve_crater(
        &self,
        grid_dims: Vector3i,
        center_grid: Vector3,
        radius: f32,
        power: f32,
        element: i32,
        seed: i32,
        mut materials: PackedByteArray,
        mut hp: PackedByteArray,
        mut soot: PackedByteArray,
        flags: PackedByteArray,
    ) -> VarDictionary {
        let mut dict = VarDictionary::new();
        if grid_dims.x <= 0 || grid_dims.y <= 0 || grid_dims.z <= 0 {
            return dict;
        }

        let res = crater::carve_crater_in_place(
            grid_dims.x as usize,
            grid_dims.y as usize,
            grid_dims.z as usize,
            center_grid.x,
            center_grid.y,
            center_grid.z,
            radius,
            power,
            element.clamp(0, 255) as u8,
            seed,
            materials.as_mut_slice(),
            hp.as_mut_slice(),
            soot.as_mut_slice(),
            flags.as_slice(),
            &self.mat_kind,
            &self.mat_hardness,
        );

        dict.set("materials", &materials.to_variant());
        dict.set("hp", &hp.to_variant());
        dict.set("soot", &soot.to_variant());
        dict.set(
            "destroyed_indices",
            &PackedInt32Array::from(res.destroyed_indices.as_slice()).to_variant(),
        );
        dict.set(
            "destroyed_mats",
            &PackedByteArray::from(res.destroyed_mats.as_slice()).to_variant(),
        );
        dict.set(
            "damaged_indices",
            &PackedInt32Array::from(res.damaged_indices.as_slice()).to_variant(),
        );
        dict.set(
            "soot_indices",
            &PackedInt32Array::from(res.soot_indices.as_slice()).to_variant(),
        );
        dict.set(
            "triggered_explosives",
            &PackedInt32Array::from(res.triggered_explosives.as_slice()).to_variant(),
        );
        dict.set(
            "support_seeds",
            &PackedInt32Array::from(res.support_seeds.as_slice()).to_variant(),
        );
        dict.set(
            "dirty_chunks",
            &PackedInt32Array::from(res.dirty_chunks.as_slice()).to_variant(),
        );
        dict
    }

    /// Runs 2-tier gravity-biased + L2-resident bitset BFS from `y == 0` / `FLAG_ANCHOR`.
    #[func]
    fn find_detached_islands(
        &mut self,
        grid_dims: Vector3i,
        materials: PackedByteArray,
        flags: PackedByteArray,
        seeds: PackedInt32Array,
        max_islands: i32,
    ) -> Array<PackedInt32Array> {
        let mut out = Array::new();
        if grid_dims.x <= 0 || grid_dims.y <= 0 || grid_dims.z <= 0 || max_islands <= 0 {
            return out;
        }
        let islands = self.collapse_ws.find_detached_islands(
            [
                grid_dims.x as usize,
                grid_dims.y as usize,
                grid_dims.z as usize,
            ],
            materials.as_slice(),
            flags.as_slice(),
            seeds.as_slice(),
            max_islands as usize,
        );
        for comp in islands {
            out.push(&PackedInt32Array::from(comp.as_slice()));
        }
        out
    }

    /// Computes read-only structural load stress and top keystone leverage hotspots for X-Ray view.
    #[func]
    fn compute_structural_xray(
        &mut self,
        materials: PackedByteArray,
        flags: PackedByteArray,
        w: i32,
        h: i32,
        d: i32,
        max_hotspots: i32,
    ) -> VarDictionary {
        let mut dict = VarDictionary::new();
        if w <= 0 || h <= 0 || d <= 0 {
            dict.set("pillar_cells", &PackedInt32Array::new().to_variant());
            dict.set("pillar_stress", &PackedFloat32Array::new().to_variant());
            dict.set("hotspot_cells", &PackedInt32Array::new().to_variant());
            dict.set("hotspot_mass", &PackedInt32Array::new().to_variant());
            return dict;
        }
        let res = self.collapse_ws.compute_structural_xray(
            [w as usize, h as usize, d as usize],
            materials.as_slice(),
            flags.as_slice(),
            max_hotspots.max(0) as usize,
        );
        dict.set(
            "pillar_cells",
            &PackedInt32Array::from(res.pillar_cells.as_slice()).to_variant(),
        );
        dict.set(
            "pillar_stress",
            &PackedFloat32Array::from(res.pillar_stress.as_slice()).to_variant(),
        );
        dict.set(
            "hotspot_cells",
            &PackedInt32Array::from(res.hotspot_cells.as_slice()).to_variant(),
        );
        dict.set(
            "hotspot_mass",
            &PackedInt32Array::from(res.hotspot_mass.as_slice()).to_variant(),
        );
        dict
    }

    /// Steps persistent voxel rubble shards against `materials` and writes packed 16-float
    /// `MultiMesh` transform+color entries in one batch.
    #[allow(clippy::too_many_arguments)]
    #[func]
    fn step_rubble_batch(
        &self,
        count: i32,
        dt: f32,
        grid_dims: Vector3i,
        origin: Vector3,
        voxel_size: f32,
        court_min: Vector3,
        court_max: Vector3,
        apron_ground_y: f32,
        materials: PackedByteArray,
        state_dict: VarDictionary,
    ) -> VarDictionary {
        let mut dict = VarDictionary::new();
        if count <= 0 || grid_dims.x <= 0 || grid_dims.y <= 0 || grid_dims.z <= 0 {
            return dict;
        }

        let mut pile_height = get_dict_packed_byte(&state_dict, "pile_height");
        let mut pos = get_dict_packed_vec3(&state_dict, "pos");
        let mut vel = get_dict_packed_vec3(&state_dict, "vel");
        let axis = get_dict_packed_vec3(&state_dict, "axis");
        let mut angle = get_dict_packed_float32(&state_dict, "angle");
        let mut spin = get_dict_packed_float32(&state_dict, "spin");
        let scale = get_dict_packed_float32(&state_dict, "scale");
        let color = get_dict_packed_color(&state_dict, "color");
        let mut sleep_timer = get_dict_packed_float32(&state_dict, "sleep_timer");
        let mut state = get_dict_packed_byte(&state_dict, "state");
        let mut settled_cell = get_dict_packed_int32(&state_dict, "settled_cell");
        let mut mm_buffer = get_dict_packed_float32(&state_dict, "mm_buffer");

        let eff_vs = if voxel_size > 0.01 {
            voxel_size
        } else {
            self.world_voxel_size
        };
        let res = rubble::step_rubble_batch(
            count as usize,
            dt,
            grid_dims.x as usize,
            grid_dims.y as usize,
            grid_dims.z as usize,
            origin,
            eff_vs,
            court_min,
            court_max,
            apron_ground_y,
            materials.as_slice(),
            pile_height.as_mut_slice(),
            pos.as_mut_slice(),
            vel.as_mut_slice(),
            axis.as_slice(),
            angle.as_mut_slice(),
            spin.as_mut_slice(),
            scale.as_slice(),
            color.as_slice(),
            sleep_timer.as_mut_slice(),
            state.as_mut_slice(),
            settled_cell.as_mut_slice(),
            mm_buffer.as_mut_slice(),
        );

        let mut bounce_pos = PackedVector3Array::new();
        let mut bounce_spd = PackedFloat32Array::new();
        for b in &res.bounces {
            bounce_pos.push(b.pos);
            bounce_spd.push(b.speed);
        }

        dict.set("active_count", &(res.active_count as i32).to_variant());
        dict.set("sleeping_count", &(res.sleeping_count as i32).to_variant());
        dict.set("pile_height", &pile_height.to_variant());
        dict.set("pos", &pos.to_variant());
        dict.set("vel", &vel.to_variant());
        dict.set("angle", &angle.to_variant());
        dict.set("spin", &spin.to_variant());
        dict.set("sleep_timer", &sleep_timer.to_variant());
        dict.set("state", &state.to_variant());
        dict.set("settled_cell", &settled_cell.to_variant());
        dict.set("mm_buffer", &mm_buffer.to_variant());
        dict.set("bounce_pos", &bounce_pos.to_variant());
        dict.set("bounce_speed", &bounce_spd.to_variant());
        dict
    }

    /// Sets per-ball Magnus curveball spin (`spin_y`) for `step_balls_batch` (defaults to 0.0).
    #[func]
    fn set_ball_spins(&mut self, spins: PackedFloat32Array) {
        self.ball_spins.clear();
        self.ball_spins.extend_from_slice(spins.as_slice());
    }

    /// 120 Hz batched swept-sphere DDA, return corridor, and split-gate solver.
    #[allow(clippy::too_many_arguments)]
    #[func]
    fn step_balls_batch(
        &mut self,
        mut pos: PackedVector3Array,
        mut prev_pos: PackedVector3Array,
        mut vel: PackedVector3Array,
        mut params: PackedFloat32Array,
        mut flags_i32: PackedInt32Array,
        materials: PackedByteArray,
        mat_kind: PackedByteArray,
        _mat_hardness: PackedByteArray,
        flags_grid: PackedByteArray,
        _elem_status: PackedByteArray,
        split_gates: PackedFloat32Array,
        player_pos: Vector3,
        tempo_params: PackedFloat32Array,
        dt: f32,
    ) -> VarDictionary {
        let mut dict = VarDictionary::new();
        let tp = tempo_params.as_slice();
        let cfg = BatchWorldConfig {
            grid_w: self.grid_dims.x,
            grid_h: self.grid_dims.y,
            grid_d: self.grid_dims.z,
            active_min: self.active_min_cell,
            active_max: self.active_max_cell,
            voxel_size: self.world_voxel_size,
            origin: self.world_origin,
            apron_y: self.world_apron_y,
            court_min: self.world_court_min,
            court_max: self.world_court_max,
            player_pos,
            return_speed_min: tp.first().copied().unwrap_or(13.5),
            return_speed_max: tp.get(1).copied().unwrap_or(19.0),
            return_gravity: tp.get(2).copied().unwrap_or(13.0),
            max_return_yaw_deg: tp.get(3).copied().unwrap_or(31.0),
            run_speed: tp.get(4).copied().unwrap_or(12.8),
            dash_speed: tp.get(5).copied().unwrap_or(26.0),
            forecourt_z: tp.get(6).copied().unwrap_or(-12.0),
            player_min_x: tp.get(7).copied().unwrap_or(self.world_court_min.x + 1.2),
            player_max_x: tp.get(8).copied().unwrap_or(self.world_court_max.x - 1.2),
            player_min_z: tp.get(9).copied().unwrap_or(-11.5),
            player_max_z: tp.get(10).copied().unwrap_or(6.5),
        };

        let kind_slice = if mat_kind.is_empty() {
            self.mat_kind.as_slice()
        } else {
            mat_kind.as_slice()
        };

        let hits = ball_physics::step_balls_batch_in_place(
            &cfg,
            dt,
            pos.as_mut_slice(),
            prev_pos.as_mut_slice(),
            vel.as_mut_slice(),
            params.as_mut_slice(),
            flags_i32.as_mut_slice(),
            materials.as_slice(),
            kind_slice,
            flags_grid.as_slice(),
            split_gates.as_slice(),
            &mut self.flyby_cooldowns,
            &self.ball_spins,
        );

        dict.set("pos", &pos.to_variant());
        dict.set("prev_pos", &prev_pos.to_variant());
        dict.set("vel", &vel.to_variant());
        dict.set("params", &params.to_variant());
        dict.set("flags_i32", &flags_i32.to_variant());
        dict.set(
            "hit_ball_idx",
            &PackedInt32Array::from(hits.hit_ball_idx.as_slice()).to_variant(),
        );
        dict.set(
            "hit_type",
            &PackedInt32Array::from(hits.hit_type.as_slice()).to_variant(),
        );
        dict.set(
            "hit_cell_idx",
            &PackedInt32Array::from(hits.hit_cell_idx.as_slice()).to_variant(),
        );
        dict.set(
            "hit_pos",
            &PackedVector3Array::from(hits.hit_pos.as_slice()).to_variant(),
        );
        dict.set(
            "hit_normal",
            &PackedVector3Array::from(hits.hit_normal.as_slice()).to_variant(),
        );
        dict.set(
            "hit_extra_i32",
            &PackedInt32Array::from(hits.hit_extra_i32.as_slice()).to_variant(),
        );
        dict
    }
}
