# Compile the experiment in isolation. The shipping shader stays untouched.
param([string]$Name='counts23')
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
    # Only this isolated build modifies the storage ABI. The last 64
    # bytes hold atomic counters. Do not use its timings for comparisons.
    python "$PSScriptRoot/engine/benchmarks/count_fragments.py" $root
    if($LASTEXITCODE){throw "instrumentation failed"}
    & ./shaders/build.ps1 *> shader.log
    & $compiler build examples/openpbr/src/openpbr_study.str -o "$root/Counts.exe" *> build-count.log
    if($LASTEXITCODE){Get-Content build-count.log -First 10;throw "count build"}
    $out=foreach($case in 'buffers','forward','filtered','reference','instances-pair-color-lit-reference'){
        & ./Counts.exe --audit $case *> "$case.log"
        if($LASTEXITCODE){Get-Content "$case.log" -Tail 6;throw "audit $case"}
        $rows=@(Get-Content "$case.log" | Where-Object {$_ -match '^counter,'})
        if ($rows.Count -ne 15) {throw "No fragment counters for $case"}
        for($i=0;$i -lt $rows.Count;$i++){"$case,$i,"+$rows[$i].Substring(8)}
    }
    @("case,frame,forward,incident,fused,pcf,scalar,mapped,extended,stack,cutout,unlit,nonempty,sets,pipelines")+$out | Set-Content counts.csv
    Get-Content counts.csv -First 3
}finally{Pop-Location}
