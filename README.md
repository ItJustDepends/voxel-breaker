# Voxel Slugger (`voxel-breaker`)

3D voxel demolition game built with **Godot 4.7.2** (GDScript + Forward Plus) and a native **Rust GDExtension** kernel (`native/voxel_kernel`) for greedy chunk meshing, swept multi-ball physics, crater carving, structural collapse BFS, structural X-Ray, and rubble simulation.

## Prerequisites

- **Godot 4.7.2**:
  - Windows: `godot` (GUI) and `godot_console` (headless CLI tests) on `PATH`, or installed via WinGet (`GodotEngine.GodotEngine`).
  - Linux / WSL2: `godot4` (or `godot`) `4.7.2-stable` `x86_64` binary on `PATH` (or `~/.local/bin/godot4`).
- **Rust toolchain** (Rust 2024 edition support):
  - `cargo`, `rustc`, and `clippy` (`rustup component add clippy`).
  - Windows: Visual Studio Build Tools (MSVC linker) for `cdylib` compilation.
  - Linux / WSL2: `cc` / `gcc` linker (`build-essential`).
- **Git** 2.x.

## Repository Layout

| Path | Contents |
| --- | --- |
| `project.godot` | Godot 4.7.2 project configuration, autoloads, global theme, icon, and input map |
| `export_presets.cfg` | Godot desktop export presets for Windows (`x86_64`) and Linux / SteamOS (`x86_64`) |
| `assets/` | App icon (`icon.svg`), UI theme (`ui_theme.tres`), and SIL OFL `Chakra Petch` fonts |
| `data/` | Data-driven JSON catalogs (economy, evolutions, prestige tree, equipment, characters, trials) |
| `translations/` | Runtime CSV localization table (`en`, `es`, `de`, `ja`) |
| `scenes/` | Main scene, arena scene, HUD, settings menu, and shop drawer |
| `scripts/` | Simulation (`sim/`), session coordinators (`session/`), economy/save (`incremental/`), stages (`levels/`), config (`config/`), rendering/audio (`view/`), UI (`ui/`), and Steam/settings (`steam/`) |
| `shaders/` | Voxel surface and teardown shaders |
| `native/voxel_kernel/` | Rust `cdylib` GDExtension crate (`voxel_kernel`) |
| `bin/` | Prebuilt `voxel_kernel.dll` (Windows), `libvoxel_kernel.so` (Linux), and `voxel_kernel.gdextension` |
| `tests/` | Headless Godot simulation, smoke, save hardening, cross-system, landmarks, clubhouse, projectile model, and progression balance suites |
| `build_and_test.ps1` | Windows one-command Rust lint/test/release build + Godot script check + headless test runner |
| `build_linux.sh` | Linux / WSL2 one-command Rust lint/test/release `.so` build + Godot script check + full headless test runner |
| `.githooks/pre-commit` | Local pre-commit gate that blocks commits on lint or test failures |

## Native Binary Tracking (`bin/voxel_kernel.dll` & `bin/libvoxel_kernel.so`)

Both `bin/voxel_kernel.dll` (Windows `x86_64`) and `bin/libvoxel_kernel.so` (Linux `x86_64`) are tracked directly in standard Git (no `git-lfs` required). Debug symbols (`bin/*.pdb`) and swap backups (`bin/voxel_kernel_prev_*.dll`) are ignored. Rebuild them at any time via `.\build_and_test.ps1` (Windows) or `./build_linux.sh` (Linux / WSL2).

## One-Command Build & Test

### Windows (PowerShell)

```powershell
.\build_and_test.ps1
```

Executes in order and exits non-zero on the first failure:

1. `cargo clippy --all-targets -- -D warnings`
2. `cargo test`
3. `cargo build --release` and copies `native/voxel_kernel/target/release/voxel_kernel.dll` to `bin/voxel_kernel.dll`
4. `godot_console --headless --check-only` across every `.gd` file in `scripts/` and `tests/`
5. `tests/run_sim_tests.gd`
6. `tests/run_integration_smoke.gd`
7. `tests/run_save_hardening_tests.gd`
8. `tests/run_cross_system_tests.gd`

Useful flags:

- `.\build_and_test.ps1 -SkipRustBuild` — run all Rust lint/unit tests and Godot suites without rebuilding/copying the release DLL.
- `.\build_and_test.ps1 -IncludeProgression` — also run `tests/run_progression_sim.gd`.
- `.\build_and_test.ps1 -GodotExe "C:\path\to\Godot_v4.7.2-stable_win64_console.exe"` — override Godot console binary discovery.

### Linux & Local WSL2

Run native Linux Rust compilation (`bin/libvoxel_kernel.so`) and the full Linux Godot 4.7.2 headless verification suite locally via WSL2 (or directly on Linux):

```powershell
wsl ./build_linux.sh --include-progression
```

Or inside WSL / Linux bash:

```bash
./build_linux.sh --include-progression
```

`build_linux.sh` uses a fast Linux-native `CARGO_TARGET_DIR` (`$HOME/.cache/voxel_kernel_linux_target` by default) so builds never collide with Windows `native/voxel_kernel/target/`, installs `bin/libvoxel_kernel.so`, sweeps `--check-only` across every `.gd` file, runs all 8 headless test suites (`sim`, `integration_smoke`, `save_hardening`, `cross_system`, `landmarks`, `clubhouse`, `projectile_models`, and `progression_sim`), and runs a 30-frame headless boot of `res://scenes/main.tscn`.

Useful flags:

- `./build_linux.sh --skip-rust-build` — run Rust lint/unit tests and all Godot suites without rebuilding `bin/libvoxel_kernel.so`.
- `./build_linux.sh --include-progression` — also run `tests/run_progression_sim.gd`.
- `./build_linux.sh --godot /path/to/godot4` — override Linux Godot binary discovery.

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
godot_console --headless --path . -s res://tests/run_cross_system_tests.gd
godot_console --headless --path . -s res://tests/run_landmarks.gd
godot_console --headless --path . -s res://tests/run_clubhouse.gd
godot_console --headless --path . -s res://tests/run_projectile_models.gd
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

`.githooks/pre-commit` runs `.\build_and_test.ps1 -SkipRustBuild` before each commit and aborts the commit if Rust clippy, Rust unit tests, Godot `--check-only`, or any mandatory Godot test suite fails.
