# Compile the experiment in isolation. The shipping shader stays untouched.
param([string]$Name='tile23')
$ErrorActionPreference='Stop'
if ($Name -notmatch '^[a-zA-Z0-9_-]+$' -or $env:VK_INSTANCE_LAYERS) {throw "Need a fresh name and native timing"}
$root=Join-Path $PSScriptRoot "build/renderer/$Name"
if (Test-Path -LiteralPath $root) {throw 'Choose a fresh directory'}
if (!$env:STRATA_HOME) {$env:STRATA_HOME=(Resolve-Path "$PSScriptRoot/../strata").Path}
$compiler=Join-Path $env:STRATA_HOME 'target/release/strata.exe'
New-Item -ItemType Directory "$root/examples" -Force | Out-Null
foreach ($item in 'engine','examples/openpbr','tools','shaders','strata.toml') {
    Copy-Item -LiteralPath "$PSScriptRoot/$item" -Destination "$root/$item" -Recurse -Force
}
Push-Location $root
try {
    foreach($kind in 'base','tile'){
        if ($kind -eq 'tile'){
            $path=Join-Path $root 'shaders/horizon.comp'
            [IO.File]::WriteAllText($path,[IO.File]::ReadAllText($path).Replace('#version 450',"#version 450`n#define TILE_TRIAL"))
        }
        & ./shaders/build.ps1 *> "shader-$kind.log"
        & $compiler build examples/openpbr/src/openpbr_study.str -o "$root/$kind.exe" *> "$kind.log"
        if($LASTEXITCODE){Get-Content "$kind.log" -First 10;throw "build $kind"}
        foreach($case in 'compute','buffers','reference') {
            $id="$kind-$case"
            & "./$kind.exe" --audit $case *> "$id.log"
            if($LASTEXITCODE){Get-Content "$id.log" -Tail 6;throw "audit $id"}
            foreach ($frame in 'one','two','three'){
                Move-Item -LiteralPath "$frame.raw" -Destination "$id-$frame.raw"
            }
        }
    }
    foreach($frame in 'one','two','three'){
        if((Get-FileHash "base-compute-$frame.raw").Hash -ne (Get-FileHash "tile-compute-$frame.raw").Hash){throw "Mismatch in $frame"}
    }
    if(Compare-Object @(Get-Content base-compute.log) @(Get-Content tile-compute.log)){throw "Auxiliary mismatch"}
} finally {Pop-Location}
& "$PSScriptRoot/renderer-paired.ps1" -Base "$root/base.exe" -Candidate "$root/tile.exe" -Name $Name -Cases @('compute','study')
