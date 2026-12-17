# Strata3D — Terrain 2 & Hybrid SDF 2 Independent Verification Runner
param([switch]$Quick)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Push-Location $PSScriptRoot
try {
    if (!$env:STRATA_HOME) { $env:STRATA_HOME = (Resolve-Path (Join-Path $PSScriptRoot '../strata')).Path }
    $compiler = Join-Path $env:STRATA_HOME 'target/release/strata.exe'
    if (-not (Test-Path $compiler)) { throw "Compiler not found: $compiler" }

    Write-Host "=== Compiler Version ==="
    & $compiler --version

    $suites = @(
        'tools/src/terrain_m01_m02_checks.str',
        'tools/src/terrain_m03_m04_checks.str',
        'tools/src/terrain_m05_m06_checks.str',
        'tools/src/terrain_m09_m10_checks.str',
        'tools/src/terrain_t2_seams_checks.str',
        'tools/src/terrain_t2_sim_checks.str',
        'tools/src/terrain_t2_session_checks.str'
    )

    $relPassed = 0
    $dbgPassed = 0
    Write-Host "`n=== Running $($suites.Count) Terrain & Hybrid SDF Test Suites (Release & Debug) ==="
    foreach ($s in $suites) {
        Write-Host "--- $s (release) ---"
        $outRel = & $compiler test $s 2>&1
        $outRel | ForEach-Object { Write-Host $_ }
        if ($LASTEXITCODE -ne 0) { throw "Failed release: $s" }
        foreach ($line in $outRel) {
            if ($line -match '^(\d+) test\(s\) passed') { $relPassed += [int]$Matches[1] }
        }
        Write-Host "--- $s (--debug) ---"
        $outDbg = & $compiler test --debug $s 2>&1
        $outDbg | ForEach-Object { Write-Host $_ }
        if ($LASTEXITCODE -ne 0) { throw "Failed debug: $s" }
        foreach ($line in $outDbg) {
            if ($line -match '^(\d+) test\(s\) passed') { $dbgPassed += [int]$Matches[1] }
        }
    }
    Write-Host "Terrain suites summary: release=$relPassed passed, debug=$dbgPassed passed"

    if (-not $Quick) {
        Write-Host "`n=== Verifying Existing Engine Tests (build.ps1 test) ==="
        powershell -ExecutionPolicy Bypass -File build.ps1 test
        if ($LASTEXITCODE -ne 0) { throw "Existing engine tests failed!" }
    }

    New-Item -ItemType Directory -Force -Path 'build/terrain' | Out-Null

    Write-Host "`n=== Running Terrain Public Consumer ==="
    & $compiler run tools/src/terrain_consumer.str
    if ($LASTEXITCODE -ne 0) { throw "Failed terrain_consumer.str" }

    Write-Host "`n=== Building & Verifying terrain_tool.exe ==="
    & $compiler build tools/src/terrain_tool.str -o build/terrain/terrain_tool.exe
    if ($LASTEXITCODE -ne 0) { throw "Failed build terrain_tool.str" }
    .\build\terrain\terrain_tool.exe bake build/terrain/breakwater.sterr
    if ($LASTEXITCODE -ne 0) { throw "Failed terrain_tool bake" }
    .\build\terrain\terrain_tool.exe validate build/terrain/breakwater.sterr
    if ($LASTEXITCODE -ne 0) { throw "Failed terrain_tool validate" }
    .\build\terrain\terrain_tool.exe inspect build/terrain/breakwater.sterr
    if ($LASTEXITCODE -ne 0) { throw "Failed terrain_tool inspect" }
    .\build\terrain\terrain_tool.exe query build/terrain/breakwater.sterr 0 16
    if ($LASTEXITCODE -ne 0) { throw "Failed terrain_tool query" }
    .\build\terrain\terrain_tool.exe export-glb build/terrain/breakwater.sterr build/terrain/breakwater.glb
    if ($LASTEXITCODE -ne 0) { throw "Failed terrain_tool export-glb" }

    [System.IO.File]::WriteAllBytes((Join-Path $PSScriptRoot 'build/terrain/corrupt.sterr'), [byte[]]@(0x53,0x54,0x45,0x52,0x99))
    .\build\terrain\terrain_tool.exe validate build/terrain/corrupt.sterr
    if ($LASTEXITCODE -eq 0) { throw "Corrupt .sterr must fail!" }
    Write-Host "  OK  corrupt .sterr rejected with exit code $LASTEXITCODE"

    Write-Host "`n=== Building & Running Vulkan TerrainLab.exe (--route-blocked, --route, --headless, --smoke) ==="
    & $compiler build tools/src/terrain_lab.str -o build/terrain/TerrainLab.exe
    if ($LASTEXITCODE -ne 0) { throw "Failed build terrain_lab.str" }

    Write-Host "--- Deliberate Failure Self-Test: TerrainLab.exe --route-blocked ---"
    $blkOut = .\build\terrain\TerrainLab.exe --route-blocked 2>&1
    $blkCode = $LASTEXITCODE
    $blkOut | ForEach-Object { Write-Host $_ }
    if ($blkCode -eq 0) { throw "--route-blocked MUST exit nonzero!" }
    if (($blkOut -join "`n") -match 'TERRAIN_ROUTE_OK') { throw "--route-blocked MUST NOT emit TERRAIN_ROUTE_OK!" }
    Write-Host "  OK  --route-blocked failed as expected with exit code $blkCode"

    Write-Host "--- Strict Breakwater Reach Route: TerrainLab.exe --route ---"
    $rtOut = .\build\terrain\TerrainLab.exe --route 2>&1
    $rtCode = $LASTEXITCODE
    $rtOut | ForEach-Object { Write-Host $_ }
    if ($rtCode -ne 0 -or (($rtOut -join "`n") -notmatch 'TERRAIN_ROUTE_OK')) { throw "TerrainLab --route failed!" }

    if (-not $Quick) {
        Write-Host "--- Fresh Multi-Material Vulkan Gallery: TerrainLab.exe --headless ---"
        $hdOut = .\build\terrain\TerrainLab.exe --headless 2>&1
        $hdCode = $LASTEXITCODE
        $hdOut | ForEach-Object { Write-Host $_ }
        if ($hdCode -ne 0 -or (($hdOut -join "`n") -notmatch 'TERRAIN_HEADLESS_OK')) { throw "TerrainLab --headless failed!" }
    }

    Write-Host "--- Real-Window Real-Input Smoke: TerrainLab.exe --smoke ---"
    $smOut = .\build\terrain\TerrainLab.exe --smoke 2>&1
    $smCode = $LASTEXITCODE
    $smOut | ForEach-Object { Write-Host $_ }
    if ($smCode -ne 0 -or (($smOut -join "`n") -notmatch 'TERRAIN_SMOKE_OK')) { throw "TerrainLab --smoke failed!" }

    if (-not $Quick) {
        Write-Host "`n=== Building & Running Release Benchmarks ==="
        & $compiler build tools/src/terrain_bench.str -o build/terrain/terrain_bench.exe
        if ($LASTEXITCODE -ne 0) { throw "Failed build terrain_bench.str" }
        .\build\terrain\terrain_bench.exe
        if ($LASTEXITCODE -ne 0) { throw "Failed terrain_bench.exe" }
    }

    Write-Host "`n=== Verifying Required Output Artifacts ==="
    $artifacts = @(
        'build/terrain/terrain_tool.exe',
        'build/terrain/TerrainLab.exe',
        'build/terrain/breakwater.sterr',
        'build/terrain/breakwater.glb',
        'build/terrain/consumer_export.glb',
        'build/terrain/shot_vista.png',
        'build/terrain/shot_arch_upper.png',
        'build/terrain/shot_arch_lower.png',
        'build/terrain/shot_tunnel.png',
        'build/terrain/shot_lod_seam.png',
        'build/terrain/shot_shoreline.png',
        'build/terrain/shot_edit.png',
        'build/terrain/shot_undo.png',
        'build/terrain/shot_inland.png'
    )
    foreach ($a in $artifacts) {
        if (-not (Test-Path $a)) { throw "Missing artifact: $a" }
        $len = (Get-Item $a).Length
        if ($len -le 0) { throw "Empty artifact: $a" }
        Write-Host ("  OK  {0,-40} ({1,10:N0} bytes)" -f $a, $len)
    }

    Write-Host "`nALL TERRAIN 2 & HYBRID SDF 2 VERIFICATION CHECKS PASSED (release=$relPassed, debug=$dbgPassed)."
} finally {
    Pop-Location
}
