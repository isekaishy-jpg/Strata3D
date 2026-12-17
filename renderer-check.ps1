# Rebuild once, then keep validation and latency measurements separate.
param([switch]$RebuildShaders, [switch]$SkipValidation, [switch]$Experiments, [switch]$Endurance, [switch]$EngineOnly, [switch]$StaticOnly)
$ErrorActionPreference='Stop'
if (!$env:STRATA_HOME) { $env:STRATA_HOME=(Resolve-Path "$PSScriptRoot/../strata").Path }
$compiler=Join-Path $env:STRATA_HOME 'target/release/strata.exe'
$logs=Join-Path $PSScriptRoot 'build/renderer/validation'
New-Item -ItemType Directory -Force -Path $logs | Out-Null
function Invoke-RendererCheck([string]$Name,[scriptblock]$Script) {
    $log=Join-Path $logs "$Name.log"
    Write-Host "Checking $Name"
    # Native stderr (compiler progress) must not be fatal under 'Stop'; the exit code and the
    # log scan below decide the result.
    $previous=$ErrorActionPreference; $ErrorActionPreference='Continue'
    try { & $Script *> $log } finally { $ErrorActionPreference=$previous }
    $code=$LASTEXITCODE
    $errors=Select-String -Path $log -Pattern 'VUID-|SYNC-HAZARD|Validation Error|error:|did not build'
    if ($code -or $errors) {
        Get-Content $log -Tail 8
        $errors | Select-Object -First 4
        throw "$Name failed ($code), see $log"
    }
}
$oldMinimal=$env:STRATA3D_MINIMAL_DEVICE
$oldLayer=$env:VK_INSTANCE_LAYERS
$oldSync=$env:VK_LAYER_VALIDATE_SYNC
Push-Location $PSScriptRoot
try {
    if ($RebuildShaders) {
        Invoke-RendererCheck shaders { ./shaders/build.ps1 }

    }
    . "$PSScriptRoot/shaders/digest.ps1"
    Test-ShaderGeneration
    if ($RebuildShaders -or $EngineOnly) {Invoke-RendererCheck layouts { ./renderer-abi.ps1 }}
    Push-Location $env:STRATA_HOME
    try {
        $files=@(Get-ChildItem tests/openpbr_*.str)
        if ($EngineOnly) {
            $files=@(Get-ChildItem tests -File | Where-Object {
                $_.Name -match '^(anim_.+|texture_(bake|pages|cutout)|openpbr_.+|procgen(_cells|_density)?|random|vk|jobs_parallel|jobs_delivery|media_ext|ui_draw|ui_virtual|slug)\.str$'
            })
            if ($files.Count -lt 33) {throw 'Missing renderer kit suite'}
        }
        if (!$files.Count) { throw 'Missing OpenPBR kit tests' }
        foreach ($file in $files) {
            Invoke-RendererCheck $file.BaseName { & $compiler test "tests/$($file.Name)" --both --no-cache }
        }
    } finally { Pop-Location }

    if ($EngineOnly) {
        Invoke-RendererCheck native { & $compiler test }
        foreach ($suite in 'checks','layer_checks','atlas_checks','resolution_checks','photometry_checks','gi_checks','media_checks','ecology_checks') {
            Invoke-RendererCheck $suite { & $compiler test "tools/src/$suite.str" --both --no-cache }
        }
        Invoke-RendererCheck pilot { & $compiler test examples/observatory/src/pilot.str --both --no-cache }
        Invoke-RendererCheck windbreak { & $compiler test examples/observatory/src/windbreak.str --both --no-cache }
        Invoke-RendererCheck finishes { & $compiler test examples/observatory/src/finishes.str --both --no-cache }
        Invoke-RendererCheck importer-build { & $compiler build tools/src/animation_lab.str -o "$logs/animation_lab.exe" }
        Invoke-RendererCheck importer {
            Push-Location $logs
            try {& ./animation_lab.exe} finally {Pop-Location}
        }
        Invoke-RendererCheck scene-tests { & $compiler test tools/src/scene_checks.str --both --no-cache }
        Invoke-RendererCheck grazing { & $compiler test tools/src/grazing_checks.str --both --no-cache }
        foreach ($module in 'core/colour','core/texture','core/transparent','core/emitters','core/shadow','environment/weather','water/waves','effects/particles','gpu/framegraph','gpu/budget','materials/openpbr_adapter',
            'gpu/family','gpu/indirect_field','gpu/registry','gpu/pipeline_cache','gpu/order','gpu/world','gpu/timing','gpu/dependencies','gpu/shadow_cache',
            'core/settings','assets/bundle','assets/residency','assets/cook','assets/district','mesh/model','mesh/clusters','gpu/vulkan') {
            Invoke-RendererCheck ($module.Replace('/','-')) { & $compiler test "engine/src/$module.str" --both --no-cache }
        }
    } else {
        Invoke-RendererCheck release { ./build.ps1 build }
        Invoke-RendererCheck native { ./build.ps1 test }
    }
    if ($StaticOnly) {Write-Host 'Static checks passed';return}
    if (!$SkipValidation) {
        $env:VK_INSTANCE_LAYERS='VK_LAYER_KHRONOS_validation'
        $env:VK_LAYER_VALIDATE_SYNC='1'
    }
    if ($EngineOnly) {
        Invoke-RendererCheck gpu { & $compiler run tools/src/ui_check.str }
    } else {
        Invoke-RendererCheck gpu { ./build.ps1 gpu }
        Invoke-RendererCheck tide { ./build.ps1 tide-check }
    }
    foreach ($lab in 'scene_lab','effects_lab','optics_lab','light_lab','gi_lab','reflection_lab') {
        Invoke-RendererCheck "$lab-build" { & $compiler build "tools/src/$lab.str" -o "$logs/$lab.exe" }
        Invoke-RendererCheck $lab { & "$logs/$lab.exe" }
    }
    if ($EngineOnly) {
        Invoke-RendererCheck observatory-build { & $compiler build examples/observatory/src/observatory.str -o "$logs/Observatory.exe" }
        foreach ($mode in 'tour','visit-smoke','queue-smoke','shader-matrix') {
            $folder=Join-Path $logs $mode
            New-Item -ItemType Directory -Path $folder -Force |Out-Null
            Invoke-RendererCheck $mode {
                Push-Location $folder
                try {& "$logs/Observatory.exe" "--$mode"} finally {Pop-Location}
            }
        }
    }
    if ($Experiments) {
        Invoke-RendererCheck reprojection { & $compiler run tools/src/reprojection_lab.str }
        Invoke-RendererCheck compute-spirv { & glslc --target-env=vulkan1.3 -O tools/compute_lab.comp -o build/renderer/compute.spv }
        Invoke-RendererCheck compute-probe { & $compiler run tools/src/compute_lab.str }
    }
    Invoke-RendererCheck effects-present { & "$logs/effects_lab.exe" --present high }
    Invoke-RendererCheck terrain-build { & $compiler build tools/src/terrain_lab.str -o "$logs/TerrainLab.exe" }
    Invoke-RendererCheck terrain { & "$logs/TerrainLab.exe" --smoke }
    Invoke-RendererCheck openpbr { ./openpbr.ps1 all }
    Invoke-RendererCheck weather { & "$logs/TerrainLab.exe" --weather }
    Invoke-RendererCheck pressure { ./build/openpbr/OpenPbrStudy.exe --pressure }
    Invoke-RendererCheck rigs { ./build/openpbr/OpenPbrStudy.exe --rigs }
    Invoke-RendererCheck regress { ./renderer-regress.ps1 }
    if ($EngineOnly) {
        Invoke-RendererCheck sequences { ./renderer-sequence.ps1 -Name validation -Extended }
    }
    Invoke-RendererCheck deep {
        Push-Location $logs
        try { & "$PSScriptRoot/build/openpbr/OpenPbrStudy.exe" --deep } finally { Pop-Location }
    }
    if (!$EngineOnly) {
    Invoke-RendererCheck route-build {
        Push-Location games/tidebreak
        try { & $compiler build src/present_bench.str -o "$logs/Route.exe" } finally { Pop-Location }
    }
    Invoke-RendererCheck route {
        Push-Location $logs
        try { & ./Route.exe } finally { Pop-Location }
    }
    }
    $env:STRATA3D_MINIMAL_DEVICE='1'
    Invoke-RendererCheck fallback { ./build/openpbr/OpenPbrStudy.exe --smoke }
    $env:STRATA3D_MINIMAL_DEVICE=$oldMinimal
    if ($Endurance) { Invoke-RendererCheck endurance { ./build/openpbr/OpenPbrStudy.exe --endurance } }
    if ($Experiments) {
        Invoke-RendererCheck projections { ./build/openpbr/OpenPbrStudy.exe --stats study }
        foreach ($trial in 'cascade','contact','penumbra','filtered','instances-pair-views-compute','msaa4','scale75','instances-pair-1','coverage','visibility','compute','dense-proxy','instances-jobs','instances-taa','instances100k','instances-edit','reference','interleaved','texture4','advanced','anisotropic','denoise','denoise-forward','gi-only','sectors','adaptive','guarded') {
            Invoke-RendererCheck $trial { ./build/openpbr/OpenPbrStudy.exe --measure $trial }
        }
    }
    Write-Host "Renderer checks passed. Logs in $logs"
} finally {
    $env:STRATA3D_MINIMAL_DEVICE=$oldMinimal
    $env:VK_INSTANCE_LAYERS=$oldLayer
    $env:VK_LAYER_VALIDATE_SYNC=$oldSync
    Pop-Location
}
