param(
    [ValidateSet('lab','smoke','soak','compare','gallery','bench','profile','full','stroke','all')]
    [string]$Mode = 'all',
    [string]$StrataHome = ''
)
$ErrorActionPreference = 'Stop'
$engine = $PSScriptRoot
if (-not $StrataHome -and $env:STRATA_HOME) { $StrataHome = $env:STRATA_HOME }
if (-not $StrataHome) {
    $StrataHome = (Resolve-Path (Join-Path $engine '..\strata')).Path
}
$env:STRATA_HOME = $StrataHome
$compiler = Join-Path $StrataHome 'target/release/strata.exe'
if (-not (Test-Path $compiler)) { throw "Compiler not found: $compiler" }

Write-Host "=== Strata3D OpenPBR runner (mode=$Mode) ==="
# The compiler reports progress on stderr; under 'Stop' with redirected output (renderer-check.ps1)
# Windows PowerShell would make that fatal. Exit codes decide failure.
function Invoke-Compiler { $previous=$ErrorActionPreference; $ErrorActionPreference='Continue'; try { & $compiler @args } finally { $ErrorActionPreference=$previous } }
Invoke-Compiler --version
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

New-Item -ItemType Directory -Force -Path (Join-Path $engine 'build/openpbr') | Out-Null

# Compile standalone OpenPBR GLSL probe to ignored output
$glslc = Get-Command glslc -ErrorAction SilentlyContinue
if ($glslc) {
    Write-Host "--- glslc shaders/openpbr_probe.frag ---"
    & $glslc.Source -fshader-stage=fragment (Join-Path $engine 'shaders/openpbr_probe.frag') -o (Join-Path $engine 'build/openpbr/openpbr_probe.spv')
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} else {
    Write-Host "WARNING: glslc unavailable; skipping shader probe compile"
}

Push-Location (Join-Path $engine 'examples/openpbr')
try {
    $exe = Join-Path $engine 'build/openpbr/OpenPbrStudy.exe'
    Write-Host "--- Building OpenPbrStudy.exe ---"
    Invoke-Compiler build src/openpbr_study.str -o $exe
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Push-Location $engine
    try {
        if ($Mode -eq 'stroke') {
            & $exe --stroke
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        if ($Mode -eq 'full') {
            & $exe --full
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        if ($Mode -eq 'profile') {
            & $exe --profile
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        if ($Mode -eq 'lab') {
            & $exe --lab
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        if ($Mode -eq 'smoke' -or $Mode -eq 'all') {
            Write-Host "--- OpenPbrStudy --smoke ---"
            & $exe --smoke
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        if ($Mode -eq 'soak' -or $Mode -eq 'all') {
            Write-Host "--- OpenPbrStudy --soak ---"
            & $exe --soak
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        if ($Mode -eq 'compare' -or $Mode -eq 'all') {
            Write-Host "--- OpenPbrStudy --compare ---"
            & $exe --compare
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        if ($Mode -eq 'gallery' -or $Mode -eq 'all') {
            Write-Host "--- OpenPbrStudy --gallery ---"
            & $exe --gallery
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        if ($Mode -eq 'bench' -or $Mode -eq 'all') {
            Write-Host "--- OpenPbrStudy --bench ---"
            & $exe --bench
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
    } finally {
        Pop-Location
    }
    Write-Host "=== Strata3D OpenPBR ($Mode) PASSED ==="
} finally {
    Pop-Location
}
