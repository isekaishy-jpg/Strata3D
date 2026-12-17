param([string]$Name='startup23')
$ErrorActionPreference='Stop'
if ($Name -notmatch '^[a-zA-Z0-9_-]+$' -or $env:VK_INSTANCE_LAYERS) {throw 'Native timing needs a simple name and no validation'}
if (!$env:STRATA_HOME) {$env:STRATA_HOME=(Resolve-Path "$PSScriptRoot/../strata").Path}
$compiler=Join-Path $env:STRATA_HOME 'target/release/strata.exe'
$dir=Join-Path $PSScriptRoot "build/renderer/$Name"
if(Test-Path -LiteralPath $dir){throw "Choose a fresh name"}
New-Item -ItemType Directory $dir | Out-Null
& $compiler build "$PSScriptRoot/examples/openpbr/src/openpbr_study.str" -o "$dir/Study.exe" *> "$dir/build.log"
if ($LASTEXITCODE) {Get-Content "$dir/build.log" -First 8;throw 'Study build'}
$old=$env:STRATA3D_CACHE
Push-Location $dir
try {
$rows=foreach($run in 1..3){
    $env:STRATA3D_CACHE=Join-Path $dir "run$run"
    foreach($kind in 'cold','warm','truncated','foreign','recovered'){
        if ($kind -in 'truncated','foreign') {
            $cache=(Get-ChildItem $env:STRATA3D_CACHE -Filter '*.vkcache'|Select-Object -First 1).FullName
            $data=[IO.File]::ReadAllBytes($cache)
            if ($kind -eq 'truncated') {$data=[byte[]]$data[0..16]}
            else {
                # Simulate a different vendor ID. Preserve the checksum
                # so identity verification is tested independently.
                $data[16]=$data[16] -bxor 1
                [IO.File]::WriteAllBytes($cache,$data)
                python -c "import pathlib,sys,functools;p=pathlib.Path(sys.argv[1]);b=p.read_bytes()[8:];h=functools.reduce(lambda h,c: ((h^c)*1099511628211)%2**64,b,1469598103934665603);p.write_bytes(h.to_bytes(8,'little')+b)" $cache
                if($LASTEXITCODE){throw 'hash failed'}
            }
            if ($kind -eq 'truncated') {[IO.File]::WriteAllBytes($cache,$data)}
        }
        $log=& ./Study.exe --measure study
        if ($LASTEXITCODE) {throw $kind}
        $log|Set-Content "$kind-$run.log"
        $logText=$log -join " "
        $read=[long]([regex]::Match($logText,'cacheRead=(\d+)').Groups[1].Value)
        if (($read -gt 0) -ne ($kind -in 'warm','recovered')) {throw "Unexpected cache read $kind $read"}
        $frames=Import-Csv frames.csv
        if($frames.Count -ne 144 -or $frames[0].gpu_valid -ne 'true'){throw "Missing first frame"}
        Move-Item frames.csv "$kind-$run.csv"
        [pscustomobject]@{run=$run;kind=$kind;bytes=$read;pipeline_us=[long]([regex]::Match($logText,'pipelineUs=(\d+)').Groups[1].Value);record_us=$frames[0].record_us;gpu_us=$frames[0].gpu_us;first_submit_us=$frames[0].submit_us}
    }
}
$rows|Export-Csv startup.csv
$rows|Format-Table
}finally{Pop-Location;$env:STRATA3D_CACHE=$old}
