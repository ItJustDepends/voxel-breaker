<#
.SYNOPSIS
    Full Rust + Godot build, static check, and headless test runner for Voxel Slugger.

.DESCRIPTION
    Executes in order and exits non-zero on any failure:
      1. cargo clippy --all-targets -- -D warnings
      2. cargo test
      3. cargo build --release + copy voxel_kernel.dll into bin\ (unless -SkipRustBuild)
      4. Godot --headless --check-only sweep across scripts\ (incl. scripts\session\) and tests\
      5. tests\run_sim_tests.gd
      6. tests\run_integration_smoke.gd
      7. tests\run_save_hardening_tests.gd
      8. tests\run_cross_system_tests.gd
      9. (Optional, with -IncludeProgression) tests\run_progression_sim.gd
#>
[CmdletBinding()]
param(
    [switch]$SkipRustBuild,
    [switch]$IncludeProgression,
    [string]$GodotExe = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = $PSScriptRoot
$CrateDir = Join-Path $RepoRoot 'native\voxel_kernel'
$BinDir = Join-Path $RepoRoot 'bin'
$TargetDll = Join-Path $CrateDir 'target\release\voxel_kernel.dll'
$DestDll = Join-Path $BinDir 'voxel_kernel.dll'

function Write-Step {
    param([string]$Message)
    Write-Host ''
    Write-Host "=== $Message ===" -ForegroundColor Cyan
}

function Invoke-Native {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [string]$WorkingDirectory = $RepoRoot
    )

    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    Push-Location $WorkingDirectory
    try {
        & $FilePath @Arguments
        $code = $LASTEXITCODE
    }
    finally {
        Pop-Location
        $ErrorActionPreference = $prevEap
    }

    if ($code -ne 0) {
        throw "Command failed with exit code ${code}: $FilePath $($Arguments -join ' ')"
    }
}

function Resolve-GodotConsole {
    param([string]$OverridePath)

    if (-not [string]::IsNullOrWhiteSpace($OverridePath)) {
        if (-not (Test-Path -LiteralPath $OverridePath)) {
            throw "Specified -GodotExe path does not exist: $OverridePath"
        }
        return (Resolve-Path -LiteralPath $OverridePath).Path
    }

    if (-not [string]::IsNullOrWhiteSpace($env:GODOT_CONSOLE) -and (Test-Path -LiteralPath $env:GODOT_CONSOLE)) {
        return (Resolve-Path -LiteralPath $env:GODOT_CONSOLE).Path
    }

    foreach ($candidate in @('godot_console', 'godot_console.cmd', 'godot_console.exe', 'Godot_v4.7.2-stable_win64_console.exe')) {
        $cmd = Get-Command $candidate -ErrorAction SilentlyContinue
        if ($null -ne $cmd) {
            return $cmd.Source
        }
    }

    $wingetRoot = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'
    if (Test-Path -LiteralPath $wingetRoot) {
        $found = Get-ChildItem -Path $wingetRoot -Filter 'Godot_*_console.exe' -Recurse -Depth 2 -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending |
            Select-Object -First 1
        if ($null -ne $found) {
            return $found.FullName
        }
    }

    throw 'Could not locate godot_console. Add godot_console to PATH, set $env:GODOT_CONSOLE, or pass -GodotExe.'
}

$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

try {
    if ($null -eq (Get-Command 'cargo' -ErrorAction SilentlyContinue)) {
        throw 'cargo was not found on PATH. Install the Rust toolchain first.'
    }

    $GodotBin = Resolve-GodotConsole -OverridePath $GodotExe
    Write-Host "Repo root : $RepoRoot"
    Write-Host "Godot CLI : $GodotBin"

    # 1. Rust clippy (zero warnings allowed)
    Write-Step '1/8 Rust Clippy (all targets, -D warnings)'
    Invoke-Native -FilePath 'cargo' -Arguments @('clippy', '--all-targets', '--', '-D', 'warnings') -WorkingDirectory $CrateDir

    # 2. Rust unit tests
    Write-Step '2/8 Rust Unit Tests (cargo test)'
    Invoke-Native -FilePath 'cargo' -Arguments @('test') -WorkingDirectory $CrateDir

    # 3. Rust release build + DLL copy
    if ($SkipRustBuild) {
        Write-Step '3/8 Rust Release Build (skipped via -SkipRustBuild)'
        if (-not (Test-Path -LiteralPath $DestDll)) {
            throw "Required native library missing: $DestDll (run without -SkipRustBuild to build it)."
        }
    }
    else {
        Write-Step '3/8 Rust Release Build & DLL Install'
        Invoke-Native -FilePath 'cargo' -Arguments @('build', '--release') -WorkingDirectory $CrateDir

        if (-not (Test-Path -LiteralPath $TargetDll)) {
            throw "Release build succeeded but DLL not found at: $TargetDll"
        }

        # Clean stray artifacts in bin\
        Get-ChildItem -Path $BinDir -Filter 'voxel_kernel_prev_*.dll' -ErrorAction SilentlyContinue | Remove-Item -Force
        Get-ChildItem -Path $BinDir -Filter '*.pdb' -ErrorAction SilentlyContinue | Remove-Item -Force

        try {
            Copy-Item -LiteralPath $TargetDll -Destination $DestDll -Force
        }
        catch {
            throw "Failed to copy $TargetDll to $DestDll (is Godot currently running and holding the DLL lock?): $_"
        }
        Write-Host "Installed fresh $DestDll ($((Get-Item -LiteralPath $DestDll).Length) bytes)"
    }

    # 4. Godot --check-only sweep across scripts/ (including scripts/session/) and tests/
    Write-Step '4/8 Godot GDScript --check-only Sweep'
    $gdFiles = @()
    foreach ($dirName in @('scripts', 'tests')) {
        $dirPath = Join-Path $RepoRoot $dirName
        if (Test-Path -LiteralPath $dirPath) {
            $gdFiles += Get-ChildItem -Path $dirPath -Recurse -Filter '*.gd' -File | Sort-Object FullName
        }
    }

    if ($gdFiles.Count -eq 0) {
        throw 'No .gd files found under scripts/ or tests/.'
    }

    $checkedCount = 0
    $failedScripts = New-Object System.Collections.Generic.List[string]
    foreach ($file in $gdFiles) {
        $rel = $file.FullName.Substring($RepoRoot.Length).TrimStart('\', '/').Replace('\', '/')
        $resPath = "res://$rel"

        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $output = & $GodotBin --headless --path $RepoRoot --check-only --script $resPath 2>&1
        $code = $LASTEXITCODE
        $ErrorActionPreference = $prevEap

        $checkedCount++
        if ($code -ne 0) {
            $failedScripts.Add($resPath)
            Write-Host "[FAIL] --check-only $resPath (exit $code)" -ForegroundColor Red
            if ($null -ne $output) {
                $output | ForEach-Object { Write-Host $_ }
            }
        }
    }

    if ($failedScripts.Count -gt 0) {
        throw "Godot --check-only failed on $($failedScripts.Count)/$checkedCount script(s): $($failedScripts -join ', ')"
    }
    Write-Host "[PASS] All $checkedCount GDScript files passed --check-only." -ForegroundColor Green

    # 5-8. Required Godot headless test suites
    $suites = @(
        @{ Step = '5/8'; Label = 'Simulation Test Suite'; RelPath = 'tests/run_sim_tests.gd' },
        @{ Step = '6/8'; Label = 'Integration Smoke Suite'; RelPath = 'tests/run_integration_smoke.gd' },
        @{ Step = '7/8'; Label = 'Save Hardening Test Suite'; RelPath = 'tests/run_save_hardening_tests.gd' },
        @{ Step = '8/8'; Label = 'Cross-System Session Test Suite'; RelPath = 'tests/run_cross_system_tests.gd' }
    )

    if ($IncludeProgression) {
        $suites += @{ Step = '9/9'; Label = 'Progression Balance Simulator'; RelPath = 'tests/run_progression_sim.gd' }
    }

    foreach ($suite in $suites) {
        $fullSuitePath = Join-Path $RepoRoot ($suite.RelPath.Replace('/', '\'))
        Write-Step "$($suite.Step) Godot Headless: $($suite.Label) ($($suite.RelPath))"
        if (-not (Test-Path -LiteralPath $fullSuitePath)) {
            throw "Missing required test suite: $($suite.RelPath)"
        }
        $resSuite = "res://$($suite.RelPath)"
        Invoke-Native -FilePath $GodotBin -Arguments @('--headless', '--path', $RepoRoot, '-s', $resSuite)
    }

    $stopwatch.Stop()
    Write-Host ''
    Write-Host "ALL CHECKS PASSED in $([Math]::Round($stopwatch.Elapsed.TotalSeconds, 2))s." -ForegroundColor Green
    exit 0
}
catch {
    $stopwatch.Stop()
    Write-Host ''
    Write-Host "[ERROR] Build/Test pipeline FAILED after $([Math]::Round($stopwatch.Elapsed.TotalSeconds, 2))s:" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}
