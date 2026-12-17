param([Parameter(Mandatory)][string]$Name,[switch]$Measure)
# Reproduce a renderer build from its actual working sources, including new kit files.
$ErrorActionPreference='Stop'
if (!$env:STRATA_HOME) {$env:STRATA_HOME=(Resolve-Path "$PSScriptRoot/../strata").Path}
if ($Name -notmatch '^[a-zA-Z0-9_-]+$' -or $env:VK_INSTANCE_LAYERS) {throw 'Use a fresh snapshot name without validation'}
$dest=Join-Path $PSScriptRoot "build/renderer/$Name"
if (Test-Path -LiteralPath $dest) {throw "Snapshot exists $Name"}
$engine=Join-Path $dest 'Strata3D'
$language=Join-Path $dest 'strata'
$prior=$env:STRATA_HOME
$cache=$env:STRATA3D_CACHE
$files=[Collections.Generic.List[object]]::new()
function Copy-RendererSource([string]$From,[string]$To,[string[]]$Paths) {
    foreach ($path in $Paths) {
        foreach ($file in (Get-ChildItem -LiteralPath (Join-Path $From $path) -Recurse -File)) {
            $rel=[IO.Path]::GetRelativePath($From,$file.FullName)
            if ($rel -match '(^|[\\/])(target|build|out|\.git|\.strata)[\\/]') {continue}
            if ($file.Extension -notin '.str','.ps1','.toml','.comp','.frag','.vert','.glsl','.h','.py') {continue}
            $out=Join-Path $To $rel
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($out))
            [IO.File]::Copy($file.FullName,$out)
            $files.Add([pscustomobject]@{path=[IO.Path]::GetRelativePath($dest,$out).Replace('\','/');sha256=(Get-FileHash -LiteralPath $out).Hash})
        }
    }
}
Copy-RendererSource $prior $language @('std','kit','tests')
Copy-RendererSource $PSScriptRoot $engine (@('strata.toml','engine','tools','shaders','examples/openpbr','examples/observatory')+@(Get-ChildItem -LiteralPath $PSScriptRoot -File -Filter '*.ps1' -Name))
$files | Sort-Object path | Export-Csv "$dest/sources.csv"
$cc=Join-Path $language 'target/release/strata.exe'
[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($cc))
[IO.File]::Copy((Join-Path $prior 'target/release/strata.exe'),$cc)
$env:STRATA_HOME=$language
$env:STRATA3D_CACHE=Join-Path $dest 'cache'
Push-Location $engine
try {
    . ./shaders/digest.ps1
    Test-ShaderGeneration
    $ver=& $cc --version
    foreach ($client in @('tools/src/scene_bench.str','tools/src/animation_lab.str','examples/observatory/src/observatory.str','tools/src/effects_lab.str','tools/src/scene_lab.str','examples/openpbr/src/openpbr_study.str')) {
        $exe=Join-Path $dest ([IO.Path]::GetFileNameWithoutExtension($client)+'.exe')
        Push-Location (Split-Path (Split-Path $client))
        try {
            & $cc build ('src/'+[IO.Path]::GetFileName($client)) -o $exe
            if ($LASTEXITCODE) {throw "Clean build failed for $client"}
        } finally {Pop-Location}
    }
    $study=Join-Path $dest 'openpbr_study.exe'
    [ordered]@{version=$ver;compiler=(Get-FileHash $cc).Hash;inputs=(Get-FileHash "$dest/sources.csv").Hash;sourceCount=$files.Count;shader=Get-ShaderDigest;study=(Get-FileHash $study).Hash;observatory=(Get-FileHash "$dest/observatory.exe").Hash;animation=(Get-FileHash "$dest/animation_lab.exe").Hash;effects=(Get-FileHash "$dest/effects_lab.exe").Hash;display=@(Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion,CurrentRefreshRate)} | ConvertTo-Json -Depth 4 |Set-Content "$dest/identity.json"
    if ($Measure) {
        & "$dest/scene_bench.exe" |Set-Content "$dest/transforms.csv"
        if ($LASTEXITCODE) {throw 'World benchmark failed'}
        ./renderer-bench.ps1 -Executable $study -Name reference -Suite all
        ./renderer-bench.ps1 -Executable $study -Name quality -Suite maturity -TimingsOnly
        ./renderer-frames.ps1 -Directory build/renderer/quality
        ./renderer-packets.ps1 -Executable $study -Name packets
        ./renderer-packets.ps1 -Executable $study -Name sweep -Sweep
        ./renderer-effects.ps1 -Executable "$dest/effects_lab.exe" -Name effects
        ./renderer-effects.ps1 -Executable "$dest/effects_lab.exe" -Name mixed -MixedOnly
        ./renderer-sequence.ps1 -Executable $study -Name reference -Extended
    }
} finally {
    Pop-Location
    $env:STRATA_HOME=$prior
    $env:STRATA3D_CACHE=$cache
}
