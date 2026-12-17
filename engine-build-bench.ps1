# Measure an isolated source copy so edits and cache warming never touch the working tree.
param([string]$Name='builds')
$ErrorActionPreference='Stop'
if($Name -notmatch '^[a-zA-Z0-9_-]+$'){throw 'Invalid run name'}
$homeKit=if($env:STRATA_HOME){$env:STRATA_HOME}else{Join-Path $PSScriptRoot '../strata'}
$cc=(Resolve-Path "$homeKit/target/release/strata.exe").Path
$ver=& $cc --version
$out=Join-Path $PSScriptRoot "build/renderer/$Name"
$dir=Join-Path $out ([guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path "$dir/app" -Force | Out-Null
Copy-Item "$PSScriptRoot/engine" "$dir/engine" -Recurse
Copy-Item "$PSScriptRoot/examples/openpbr/src" "$dir/app/src" -Recurse
Copy-Item "$PSScriptRoot/tools/src/scene_bench.str" "$dir/app/scene.str"
Copy-Item "$PSScriptRoot/examples/observatory/src" "$dir/app/district" -Recurse
foreach ($file in 'animation_lab.str','articulation.str') {
    Copy-Item "$PSScriptRoot/tools/src/$file" "$dir/app/$file"
}
@"
[package]
name = "sizes"
version = "0.1.0"
entry = "minimal.str"
[dev-dependencies]
strata3d = "../engine"
"@ | Set-Content "$dir/app/strata.toml"
"use kit.strata3d.core.material`nup fn main() -> i64 { return if sizeof(material.Instance)==128 {0} else {1} }" | Set-Content "$dir/app/minimal.str"
$rows=@()
Push-Location "$dir/app"
try {
    foreach($stage in 'fresh','repeat','leaf','shared') {
        if($stage -eq 'leaf'){ Add-Content '../engine/src/assets/world.str' "`n// incremental leaf probe" }
        if($stage -eq 'shared'){ Add-Content '../engine/src/core/material.str' "`n// shared edit probe" }
        foreach($src in 'minimal.str','scene.str','animation_lab.str','src/openpbr_study.str','district/observatory.str') {
            $exe=[IO.Path]::GetFileNameWithoutExtension($src)+'.exe'
            $timer=[Diagnostics.Stopwatch]::StartNew()
            $proc=Start-Process $cc -ArgumentList @('build',$src,'-o',$exe) -WorkingDirectory $PWD.Path -PassThru -WindowStyle Hidden -RedirectStandardOutput "$dir/$stage-$exe.log" -RedirectStandardError "$dir/$stage-$exe.err"
            $peak=0L
            while(!$proc.WaitForExit(5)){ $proc.Refresh(); $peak=[math]::Max($peak,[long]$proc.PeakWorkingSet64) }
            $timer.Stop()
            if($proc.ExitCode){ Get-Content "$dir/$stage-$exe.err"; throw "Build failed for $src" }
            $bytes=[IO.File]::ReadAllBytes((Resolve-Path $exe))
            $str=[Text.Encoding]::Latin1.GetString($bytes)
            $modules=[regex]::Matches($str,'\x03\x02\x23\x07[\x00-\xFF]{2}\x01\x00').Count
            Copy-Item $exe "$dir/$stage-$exe"
            $rows+=[pscustomobject]@{compiler=$ver;stage=$stage;source=$src;ms=$timer.ElapsedMilliseconds;peak=$peak;bytes=$bytes.Length;spirvHeaders=$modules}
        }
    }
    $rows | Export-Csv "$out/builds.csv"
    & python "$PSScriptRoot/engine/benchmarks/linked_spirv.py" "$dir" "$out/builds.csv"
    if ($LASTEXITCODE) {throw 'Failed linked module inventory'}
    Import-Csv "$out/builds.csv" | Format-Table
} finally { Pop-Location }
