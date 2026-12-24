#!/usr/bin/env bash
# Native Linux / WSL2 build, static check, and headless test runner for Voxel Slugger.
#
# Usage:
#   ./build_linux.sh [--skip-rust-build] [--include-progression] [--godot <path>]
#
# Runs in order and exits non-zero on the first failure:
#   1. cargo clippy --all-targets -- -D warnings
#   2. cargo test
#   3. cargo build --release + install bin/libvoxel_kernel.so (unless --skip-rust-build)
#   4. Godot 4.7.2 --headless --check-only sweep across scripts/ and tests/
#   5. All Godot headless test suites (sim, smoke, save hardening, cross-system,
#      landmarks, clubhouse, projectile models, plus progression with --include-progression)
#   6. 30-frame headless res://scenes/main.tscn boot check

set -euo pipefail

SKIP_RUST_BUILD=0
INCLUDE_PROGRESSION=0
GODOT_OVERRIDE=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --skip-rust-build)
            SKIP_RUST_BUILD=1
            shift
            ;;
        --include-progression)
            INCLUDE_PROGRESSION=1
            shift
            ;;
        --godot)
            if [[ $# -lt 2 ]]; then
                echo "[ERROR] --godot requires a path argument." >&2
                exit 2
            fi
            GODOT_OVERRIDE="$2"
            shift 2
            ;;
        -h|--help)
            sed -n '2,15p' "$0"
            exit 0
            ;;
        *)
            echo "[ERROR] Unknown argument: $1" >&2
            exit 2
            ;;
    esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$SCRIPT_DIR"
CRATE_DIR="$REPO_ROOT/native/voxel_kernel"
BIN_DIR="$REPO_ROOT/bin"
DEST_SO="$BIN_DIR/libvoxel_kernel.so"

# Ensure user-space Rust and Godot binaries are on PATH
if [[ -f "$HOME/.cargo/env" ]]; then
    # shellcheck disable=SC1091
    source "$HOME/.cargo/env"
fi
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"

# Keep Linux Cargo target artifacts on native Linux/WSL filesystem for speed
# and to avoid clashing with Windows native/voxel_kernel/target/
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$HOME/.cache/voxel_kernel_linux_target}"
TARGET_SO="$CARGO_TARGET_DIR/release/libvoxel_kernel.so"

resolve_godot() {
    if [[ -n "$GODOT_OVERRIDE" ]]; then
        if [[ ! -x "$GODOT_OVERRIDE" ]]; then
            echo "[ERROR] Specified --godot binary is not executable: $GODOT_OVERRIDE" >&2
            exit 1
        fi
        echo "$GODOT_OVERRIDE"
        return 0
    fi
    if [[ -n "${GODOT_BIN:-}" && -x "${GODOT_BIN}" ]]; then
        echo "$GODOT_BIN"
        return 0
    fi
    for cand in godot4 godot "$HOME/.local/bin/godot4"; do
        if command -v "$cand" >/dev/null 2>&1; then
            command -v "$cand"
            return 0
        fi
    done
    echo "[ERROR] Could not locate Linux Godot 4.7.2 binary (godot4 / godot / ~/.local/bin/godot4)." >&2
    exit 1
}

write_step() {
    printf '\n=== %s ===\n' "$1"
}

if ! command -v cargo >/dev/null 2>&1; then
    echo "[ERROR] cargo was not found on PATH. Install Rust via rustup first." >&2
    exit 1
fi

GODOT_EXE="$(resolve_godot)"
START_SEC="$(date +%s)"

echo "Repo root       : $REPO_ROOT"
echo "Cargo target dir: $CARGO_TARGET_DIR"
echo "Godot CLI       : $GODOT_EXE ($("$GODOT_EXE" --version))"

# 1. Rust clippy
write_step "1/6 Rust Clippy (all targets, -D warnings)"
(cd "$CRATE_DIR" && cargo clippy --all-targets -- -D warnings)

# 2. Rust unit tests
write_step "2/6 Rust Unit Tests (cargo test)"
(cd "$CRATE_DIR" && cargo test)

# 3. Rust release build + .so install
if [[ "$SKIP_RUST_BUILD" -eq 1 ]]; then
    write_step "3/6 Rust Release Build (skipped via --skip-rust-build)"
    if [[ ! -f "$DEST_SO" ]]; then
        echo "[ERROR] Missing native library: $DEST_SO (run without --skip-rust-build to build it)." >&2
        exit 1
    fi
else
    write_step "3/6 Rust Release Build & libvoxel_kernel.so Install"
    (cd "$CRATE_DIR" && cargo build --release)
    if [[ ! -f "$TARGET_SO" ]]; then
        echo "[ERROR] Release build succeeded but .so not found at: $TARGET_SO" >&2
        exit 1
    fi
    cp -f "$TARGET_SO" "$DEST_SO"
    chmod 0755 "$DEST_SO" 2>/dev/null || true
    SO_BYTES="$(wc -c < "$DEST_SO")"
    echo "Installed fresh $DEST_SO ($SO_BYTES bytes)"
fi

# 4. Godot --check-only sweep across scripts/ and tests/
write_step "4/6 Godot GDScript --check-only Sweep"
mapfile -t GD_FILES < <(find "$REPO_ROOT/scripts" "$REPO_ROOT/tests" -type f -name '*.gd' | LC_ALL=C sort)
if [[ "${#GD_FILES[@]}" -eq 0 ]]; then
    echo "[ERROR] No .gd files found under scripts/ or tests/." >&2
    exit 1
fi

CHECKED=0
FAILED_SCRIPTS=()
for f in "${GD_FILES[@]}"; do
    rel="${f#"$REPO_ROOT"/}"
    res="res://$rel"
    set +e
    out="$("$GODOT_EXE" --headless --path "$REPO_ROOT" --check-only --script "$res" 2>&1)"
    rc=$?
    set -e
    CHECKED=$((CHECKED + 1))
    if [[ "$rc" -ne 0 ]]; then
        FAILED_SCRIPTS+=("$res")
        echo "[FAIL] --check-only $res (exit $rc)" >&2
        printf '%s\n' "$out" >&2
    fi
done

if [[ "${#FAILED_SCRIPTS[@]}" -gt 0 ]]; then
    echo "[ERROR] Godot --check-only failed on ${#FAILED_SCRIPTS[@]}/$CHECKED script(s): ${FAILED_SCRIPTS[*]}" >&2
    exit 1
fi
echo "[PASS] All $CHECKED GDScript files passed --check-only."

# 5. Headless Godot test suites
write_step "5/6 Godot Headless Test Suites"
SUITES=(
    "tests/run_sim_tests.gd"
    "tests/run_integration_smoke.gd"
    "tests/run_save_hardening_tests.gd"
    "tests/run_cross_system_tests.gd"
    "tests/run_landmarks.gd"
    "tests/run_clubhouse.gd"
    "tests/run_projectile_models.gd"
)
if [[ "$INCLUDE_PROGRESSION" -eq 1 ]]; then
    SUITES+=("tests/run_progression_sim.gd")
fi

for suite in "${SUITES[@]}"; do
    full_path="$REPO_ROOT/$suite"
    if [[ ! -f "$full_path" ]]; then
        echo "[ERROR] Missing required test suite: $suite" >&2
        exit 1
    fi
    printf '\n--- Running res://%s ---\n' "$suite"
    "$GODOT_EXE" --headless --path "$REPO_ROOT" -s "res://$suite"
done

# 6. 30-frame headless main.tscn boot check
write_step "6/6 Godot Headless 30-Frame Boot Check (res://scenes/main.tscn)"
"$GODOT_EXE" --headless --path "$REPO_ROOT" --quit-after 30 res://scenes/main.tscn

END_SEC="$(date +%s)"
ELAPSED=$((END_SEC - START_SEC))
printf '\nALL LINUX CHECKS PASSED in %ds.\n' "$ELAPSED"
exit 0
