# A separate working directory keeps each capture, cache and bookmark local.
param([ValidateSet('visit','visit-high','tour','tour-high','tour-direct','tour-general','tour-buffers',
    'motion','motion-direct','queue','queue-high','queue-general','queue-smoke','visit-smoke','tails','tails-high',
    'planar','no-ssr','shader-inspect','shader-bench','shader-matrix','shader-families','cook','crossing','stream','forest','media','diffuse')][string]$Mode='visit',
    [switch]$Validation,[switch]$NoBuild)
$ErrorActionPreference='Stop'
if (!$env:STRATA_HOME) {$env:STRATA_HOME=(Resolve-Path "$PSScriptRoot/../strata").Path}
$compiler=Join-Path $env:STRATA_HOME 'target/release/strata.exe'
. "$PSScriptRoot/shaders/digest.ps1"
Test-ShaderGeneration
$out=Join-Path $PSScriptRoot 'build/observatory'
$exe=Join-Path $out 'Observatory.exe'
$layer=$env:VK_INSTANCE_LAYERS
$sync=$env:VK_LAYER_VALIDATE_SYNC
$live=$Mode -in 'visit','visit-high'
$dir=if ($live) {Join-Path $out $Mode} else {Join-Path $out "$Mode-$([guid]::NewGuid())"}
New-Item -ItemType Directory -Force -Path $dir | Out-Null
Push-Location $PSScriptRoot
try {
    if (!$NoBuild) {
        & $compiler build examples/observatory/src/observatory.str -o $exe
        if ($LASTEXITCODE) {throw 'Observatory build failed'}
    }
    if ($Validation) {
        $env:VK_INSTANCE_LAYERS='VK_LAYER_KHRONOS_validation'
        $env:VK_LAYER_VALIDATE_SYNC='1'
    }
    Set-Location $dir
    Write-Host "Running $Mode in $dir"
    # Keep even a single option as a one-element array. Splatting a
    # scalar string would pass one argument for every character.
    [string[]]$options=@()
    if ($Mode -ne 'crossing') {$options=@("--$Mode")}
    if ($live) {& $exe @options} else {
        & $exe @options *> obs.log
        Get-Content obs.log -Tail 3
    }
    if ($LASTEXITCODE) {throw "Observatory returned $LASTEXITCODE"}
    if ($Mode -like 'tour*' -and !(Test-Path 'frames.csv')) {throw "Missing tour telemetry for $Mode"}
    if (!$live -and (Select-String -Path obs.log -Pattern 'VUID-|SYNC-HAZARD|Validation Error')) {throw 'Validation reported errors'}
} finally {
    $env:VK_INSTANCE_LAYERS=$layer
    $env:VK_LAYER_VALIDATE_SYNC=$sync
    Pop-Location
}
