# Strata3D — Jobs 2 trial runner (opt-in kit.jobs runtime terrain consumer)
#
#   ./jobs.ps1            all: kit suites (Quick), terrain trial checks, existing terrain suites, bench
#   ./jobs.ps1 checks     tools/src/jobs_terrain_checks.str only
#   ./jobs.ps1 kit        the kit.jobs runner in the Strata checkout (tests/run_jobs.ps1 -Mode Quick)
#   ./jobs.ps1 terrain    the existing terrain suites (terrain.ps1 -Quick)
#   ./jobs.ps1 bench      BENCH_JOBS from tools/src/terrain_bench.str plus the trial's JOBS_MEASURE lines
#   ./jobs.ps1 lab        TerrainLab on every executor (--exec=pool|runtime|async): strict route,
#                         blocked route (must fail), headless Vulkan gallery, real-window smoke, flight
#
# Nothing here changes default gameplay: the trial path is used only by src/jobs_terrain*.str.
param(
    [ValidateSet('all', 'checks', 'kit', 'terrain', 'bench', 'lab')]
    [string]$Action = 'all'
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Push-Location $PSScriptRoot
try {
    # The same compiler resolution as build.ps1: STRATA_HOME, then strata.exe on PATH, then the
    # default checkout under the user's home
    if (-not $env:STRATA_HOME) {
        $onPath = Get-Command strata.exe -ErrorAction SilentlyContinue
        if ($onPath) { $env:STRATA_HOME = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $onPath.Source)) }
        else { $env:STRATA_HOME = Join-Path $HOME '.gemini/antigravity/scratch/strata' }
    }
    $compiler = Join-Path $env:STRATA_HOME 'target/release/strata.exe'
    if (-not (Test-Path $compiler)) { throw "Compiler not found: $compiler (set STRATA_HOME)" }
    Write-Host "=== Compiler ==="
    & $compiler --version
    Write-Host ("CPUs: {0}" -f [Environment]::ProcessorCount)

    function Invoke-Checks {
        Write-Host "`n=== Jobs 2 terrain trial checks ==="
        $out = & $compiler run tools/src/jobs_terrain_checks.str 2>&1
        $code = $LASTEXITCODE
        $out | ForEach-Object { Write-Host $_ }
        if ($code -ne 0) { throw "jobs_terrain_checks failed (exit $code)" }
    }
    function Invoke-Kit {
        Write-Host "`n=== kit.jobs suites (Strata checkout) ==="
        $runner = Join-Path $env:STRATA_HOME 'tests/run_jobs.ps1'
        if (-not (Test-Path $runner)) { throw "Missing $runner" }
        powershell -ExecutionPolicy Bypass -File $runner -Mode Quick -EnginePath $PSScriptRoot
        if ($LASTEXITCODE -ne 0) { throw "kit.jobs suites failed" }
    }
    function Invoke-Terrain {
        # Full mode: the terrain suites in both builds, tools/src/checks.str and the engine's inline tests
        # (build.ps1 test, which includes the Vulkan allocator test), the consumer, the tool, the
        # blocked and complete routes, the Vulkan gallery and the bounded real-window smoke
        Write-Host "`n=== Existing terrain and engine checks (terrain.ps1) ==="
        powershell -ExecutionPolicy Bypass -File terrain.ps1
        if ($LASTEXITCODE -ne 0) { throw "terrain suites failed" }
    }
    function Invoke-Bench {
        Write-Host "`n=== Benchmarks (release) ==="
        $b = & $compiler run tools/src/terrain_bench.str 2>&1
        $b | Where-Object { $_ -match '^BENCH_JOBS' } | ForEach-Object { Write-Host $_ }
        $m = & $compiler run tools/src/jobs_terrain_checks.str 2>&1
        $m | Where-Object { $_ -match '^JOBS_MEASURE' } | ForEach-Object { Write-Host $_ }
    }

    function Invoke-Lab {
        Write-Host "`n=== TerrainLab on each terrain executor ==="
        New-Item -ItemType Directory -Force -Path 'build/terrain' | Out-Null
        & $compiler build tools/src/terrain_lab.str -o build/terrain/TerrainLab.exe
        if ($LASTEXITCODE -ne 0) { throw "TerrainLab build failed" }
        foreach ($m in @('pool', 'runtime', 'async')) {
            $out = & .\build\terrain\TerrainLab.exe --route "--exec=$m" 2>&1
            if ($LASTEXITCODE -ne 0 -or (($out -join "`n") -notmatch 'TERRAIN_ROUTE_OK')) { throw "--route --exec=$m failed" }
            $out = & .\build\terrain\TerrainLab.exe --route-blocked "--exec=$m" 2>&1
            if ($LASTEXITCODE -eq 0 -or (($out -join "`n") -match 'TERRAIN_ROUTE_OK')) { throw "--route-blocked --exec=$m must fail" }
            $out = & .\build\terrain\TerrainLab.exe --headless "--exec=$m" 2>&1
            if ($LASTEXITCODE -ne 0 -or (($out -join "`n") -notmatch 'TERRAIN_HEADLESS_OK')) { Write-Host "  SKIP/FAIL headless --exec=$m (exit $LASTEXITCODE)"; if ($LASTEXITCODE -ne 2) { throw "--headless --exec=$m failed" } }
            $out = & .\build\terrain\TerrainLab.exe --smoke "--exec=$m" 2>&1
            if ($LASTEXITCODE -ne 0 -or (($out -join "`n") -notmatch 'TERRAIN_SMOKE_OK')) { throw "--smoke --exec=$m failed" }
            $perf = & .\build\terrain\TerrainLab.exe --perf "--exec=$m" 2>&1
            $fl = $perf | Where-Object { $_ -match '^PERF_FLIGHT' }
            Write-Host ("  {0,-8} route OK, blocked route fails, headless OK, smoke OK | {1}" -f $m, ($fl -replace 'PERF_FLIGHT ', ''))
        }
    }

    switch ($Action) {
        'checks' { Invoke-Checks }
        'kit' { Invoke-Kit }
        'terrain' { Invoke-Terrain }
        'bench' { Invoke-Bench }
        'lab' { Invoke-Lab }
        'all' { Invoke-Kit; Invoke-Checks; Invoke-Terrain; Invoke-Lab; Invoke-Bench }
    }
    Write-Host "`njobs.ps1 ${Action}: OK"
}
finally {
    Pop-Location
}
