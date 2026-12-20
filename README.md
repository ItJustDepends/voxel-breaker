# Voxel Slugger (`voxel-breaker`)

3D voxel demolition game built with **Godot 4.7.2** (GDScript + Forward Plus) and a native **Rust GDExtension** kernel (`native/voxel_kernel`) for greedy chunk meshing, swept multi-ball physics, crater carving, structural collapse BFS, and rubble simulation.

## Prerequisites

- **Godot 4.7.2** (standard + console binaries):
  - Windows: `godot` (GUI) and `godot_console` (headless CLI tests) on `PATH`, or installed via WinGet (`GodotEngine.GodotEngine`).
- **Rust toolchain** (Rust 2024 edition support):
  - `cargo`, `rustc`, and `clippy` (`rustup component add clippy`).
  - Windows: Visual Studio Build Tools (MSVC linker) for `cdylib` compilation.
- **Git** 2.x.

## Repository Layout

| Path | Contents |
| --- | --- |
| `project.godot` | Godot 4.7.2 project configuration, autoloads, and input map |
| `scenes/` | Main scene, arena scene, HUD, settings menu, and shop drawer |
| `scripts/` | Simulation (`sim/`), economy/save (`incremental/`), stages (`levels/`), config (`config/`), rendering/audio (`view/`), UI (`ui/`), and Steam/settings (`steam/`) |
| `shaders/` | Voxel surface and teardown shaders |
| `native/voxel_kernel/` | Rust `cdylib` GDExtension crate (`voxel_kernel`) |
| `bin/` | Prebuilt `voxel_kernel.dll` and `voxel_kernel.gdextension` manifest |
| `tests/` | Headless Godot simulation, integration smoke, save hardening, and progression balance test suites |
| `build_and_test.ps1` | One-command Rust lint/test/release build + Godot script check + headless test runner |
| `.githooks/pre-commit` | Pre-commit gate that blocks commits on lint or test failures |

## Native Binary Tracking (`bin/voxel_kernel.dll`)

`bin/voxel_kernel.dll` (~3 MB) is tracked directly in standard Git (not Git LFS, so cloning requires no `git-lfs` installation). Debug symbols (`bin/*.pdb`) and swap backups (`bin/voxel_kernel_prev_*.dll`) are ignored. Rebuild and refresh `bin/voxel_kernel.dll` at any time via `.\build_and_test.ps1`.

## One-Command Build & Test

Run the full verification pipeline from the repository root:

```powershell
.\build_and_test.ps1
```

This executes, in order, and exits non-zero on the first failure:

1. `cargo clippy --all-targets -- -D warnings`
2. `cargo test`
3. `cargo build --release` and copies `native/voxel_kernel/target/release/voxel_kernel.dll` to `bin/voxel_kernel.dll`
4. `godot_console --headless --check-only` across every `.gd` file in `scripts/` and `tests/`
5. `tests/run_sim_tests.gd`
6. `tests/run_integration_smoke.gd`
7. `tests/run_save_hardening_tests.gd`

Useful flags:

- `.\build_and_test.ps1 -SkipRustBuild` — run all Rust lint/unit tests and Godot suites without rebuilding/copying the release DLL.
- `.\build_and_test.ps1 -IncludeProgression` — also run `tests/run_progression_sim.gd`.
- `.\build_and_test.ps1 -GodotExe "C:\path\to\Godot_v4.7.2-stable_win64_console.exe"` — override Godot console binary discovery.

## Running Checks Individually

### Rust (`native/voxel_kernel`)

```powershell
Push-Location native\voxel_kernel
cargo clippy --all-targets -- -D warnings
cargo test
cargo build --release
Pop-Location
```

### Godot Headless Test Suites

```powershell
godot_console --headless --path . -s res://tests/run_sim_tests.gd
godot_console --headless --path . -s res://tests/run_integration_smoke.gd
godot_console --headless --path . -s res://tests/run_save_hardening_tests.gd
godot_console --headless --path . -s res://tests/run_progression_sim.gd
```

## Launching the Game

Run directly from the repository root:

```powershell
godot --path .
```

Or open `project.godot` in the Godot 4.7.2 Editor and press **F5**.

## Git Pre-Commit Hooks

This repository stores its commit hooks in `.githooks/`. On a fresh clone, enable them once:

```powershell
git config core.hooksPath .githooks
```

`.githooks/pre-commit` runs `.\build_and_test.ps1 -SkipRustBuild` before each commit and aborts the commit if Rust clippy, Rust unit tests, Godot `--check-only`, or any Godot test suite fails.
