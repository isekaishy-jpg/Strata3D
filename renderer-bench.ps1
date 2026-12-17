# Baseline and candidate must be run with the same GPU, power settings and driver.
param(
    [string]$Name='candidate', [string]$Compare='',
    [ValidateSet('quick','all','single','maturity')][string]$Suite='quick',
    [string]$Case='study', [switch]$Stats, [switch]$FailOnRegression,
    [string]$Executable='', [double]$Limit=15, [switch]$TimingsOnly
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/shaders/digest.ps1"
Test-ShaderGeneration
$digest=Get-ShaderDigest
if ($Name -notmatch '^[a-zA-Z0-9_-]+$' -or $Case -notmatch '^[a-zA-Z0-9_-]+$') { throw 'Invalid benchmark name' }
$dir=Join-Path $PSScriptRoot "build/renderer/$Name"
New-Item -ItemType Directory -Force -Path $dir | Out-Null
if (!$env:STRATA_HOME) { $env:STRATA_HOME=(Resolve-Path "$PSScriptRoot/../strata").Path }
if (!$Executable) {
    $Executable=Join-Path $dir 'Study.exe'
    Push-Location "$PSScriptRoot/examples/openpbr"
    try {
        & "$env:STRATA_HOME/target/release/strata.exe" build src/openpbr_study.str -o $Executable
        if ($LASTEXITCODE) { throw 'Build failed' }
    } finally { Pop-Location }
}
$Executable=(Resolve-Path $Executable).Path
$compilerHash=(Get-FileHash "$env:STRATA_HOME/target/release/strata.exe").Hash
$binaryHash=(Get-FileHash $Executable).Hash
$cases=@('study','empty','fifo','flat','simple','simple-sun','simple-multi','direct','no-shadows','ao','sun')
$all=$cases+@('empty-fifo','visibility','compute','gi-only','denoise','denoise-forward','reference','interleaved','forward','flat-taa','flat100k','flat1m','flat10m','dense-sun','dense-multi','dense-proxy','bare','anisotropic','advanced','texture1','texture4','sectors','guarded','adaptive','shadow256','lights16','lights128','overdraw','coverage','instances100','instances10k','instances-jobs','instances-edit','instances100k','instances-taa','full','panel','terrain')
$extra=@('visible-water','visible-water-split','visible-sky','visible-sky-split','lights-away','far-control','far-water','far-sky','low','med','scale75','msaa4','instances-pair-reference','instances-pair-1','instances-pair-16','instances-pair-5000','instances-pair-color','instances-pair-color-reference')
$all+=$extra

$maturity=@('study','cascade','penumbra','stable','filtered','forward','contact','scale75')
if ($Suite -eq 'maturity') { $cases=$maturity }
if ($Suite -eq 'all') { $cases=$all }
if ($Suite -eq 'single') {
    if (($all+$maturity) -cnotcontains $Case) { throw "Unknown test $Case" }
    $cases=@($Case)
}
$baseline=@{}
if ($Compare) {
    $Compare=(Resolve-Path -LiteralPath $Compare).Path
    if ((Split-Path -Parent $Compare) -eq $dir) { throw 'Candidate would overwrite reference captures' }
}
if ($Limit -lt 0) { throw 'Limit must be non-negative' }
$adapters=@(Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion,CurrentRefreshRate)
ConvertTo-Json -InputObject $adapters | Set-Content "$dir/display.json"
if ($Compare) {
    foreach ($row in (Get-Content -Raw -LiteralPath $Compare | ConvertFrom-Json)) { $baseline[$row.trial]=$row }
}
$failures=0
$results=@()
$report=Join-Path $PSScriptRoot 'build/renderer/spirv.json'
if (Test-Path -LiteralPath $report) {
    Copy-Item -LiteralPath $report -Destination (Join-Path $dir 'spirv.json')
    if ($Compare) {
        $priorReport=Join-Path (Split-Path -Parent $Compare) 'spirv.json'
        $namedReport=Join-Path (Split-Path -Parent $Compare) ([IO.Path]::GetFileNameWithoutExtension($Compare)+'-spirv.json')
        if (Test-Path -LiteralPath $namedReport) { $priorReport=$namedReport }
        if (Test-Path -LiteralPath $priorReport) {
            $sizes=@{}
            foreach ($old in (Get-Content -Raw $priorReport | ConvertFrom-Json)) { $sizes[$old.stage]=$old.instructions }
            foreach ($stage in (Get-Content -Raw $report | ConvertFrom-Json)) {
                $old=$sizes[$stage.stage]
                if ($old -and $stage.instructions -gt $old*(1+$Limit/100)) {
                    Write-Warning "$($stage.stage) SPIR-V grew from $old to $($stage.instructions) instructions"
                    $failures++
                }
            }
        }
    }
}
$mode=if ($Stats) { '--stats' } else { '--measure' }
Push-Location $dir
try {
    foreach ($trial in $cases) {
        $log=& $Executable $mode $trial
        $code=$LASTEXITCODE
        $log | Set-Content "$trial.log"
        if ($code) { throw "$trial failed ($code)" }
        $r=[ordered]@{trial=$trial; statistics=$Stats.IsPresent; schema=2; compiler=$compilerHash; shaders=$digest; binary=$binaryHash}
        Move-Item -LiteralPath frames.csv -Destination "$trial.csv" -Force
        $samples=Import-Csv "$trial.csv"
        if ($samples.Count -lt 120 -or @($samples | Where-Object {$_.gpu_valid -ne 'true'}).Count) { throw "Incomplete telemetry for $trial" }
        foreach ($line in $log) {
            if ($line -match '^(.+?) (?:us|count) +p50=(\d+) p95=(\d+) p99=(\d+)$') {
                $r[$Matches[1]]=@([int64]$Matches[2],[int64]$Matches[3],[int64]$Matches[4])
            } elseif ($line -match '^COUNTERS ') {
                foreach ($m in [regex]::Matches($line,'(\w+)=(\d+)')) { $r[$m.Groups[1].Value]=[int64]$m.Groups[2].Value }
            } elseif ($line -match '^Paint updates=(\d+) region bytes=(\d+)') {
                $r.paintUpdates=[int64]$Matches[1]; $r.paintBytes=[int64]$Matches[2]
            } elseif ($line -match '^Cold frame us=(\d+)') { $r.coldUs=[int64]$Matches[1] }
        }
        $dims=@{low=@(960,540);med=@(1280,720);scale75=@(1440,810)}[$trial]
        if (!$dims) { $dims=@(1920,1080) }
        $expected=if ($trial -eq 'msaa4') {4} else {1}
        if (!$r['GPU total'] -or $r.width -ne $dims[0] -or $r.height -ne $dims[1] -or $r.samples -ne $expected -or !$r.driver) { throw "Invalid workload $trial" }
        $us=$r['GPU total'][0]
        Write-Host "$trial GPU $us us, queued $($r['Queued frame'][0]) us"
        if ($Compare) {
            $old=$baseline[$trial]
            if (!$old) {
                if ($extra -notcontains $trial -or $baseline.study.schema -eq 2) { throw "Reference lacks $trial" }
                Write-Host "New 2.1 trial $trial"
                $old=[pscustomobject]$r
            }
            $fields=@('filter','history','triangles','shadowTriangles','shadowViews','plan')
            if ($old.schema -eq 2) {
                $fields+=@('vendor','device','driver','compiler','scene','lights','sunLights','assigned','dropped','submitted','shadowSize','cascades','effects','scale','requestSamples','requestVsync','displayW','displayH','textureLimit','anisotropy','lodPixels','reasons','actualFlags')
            }
            foreach ($field in $fields) {
                if ($r[$field] -ne $old.$field) { throw "Changed workload in $trial at $field ($($old.$field) -> $($r[$field]))" }
            }
            if ($r.statistics -ne $old.statistics -or $r.presentMode -ne $old.presentMode -or $r.samples -ne $old.samples -or $r.width -ne $old.width -or $r.height -ne $old.height) { throw "Incompatible comparison for $trial" }
            foreach ($metric in 'GPU total','CPU record','Draw preparation','Queued frame') {
                foreach ($i in 0..2) {
                    $prior=$old.$metric[$i]
                    $now=$r[$metric][$i]
                    $noise=if ($metric -in 'GPU total','Queued frame') { @(75,250,500)[$i] } else { @(20,75,150)[$i] }
                    $percent=@(50,95,99)[$i]
                    if ($now -gt $prior*(1+$Limit/100) -and $now-$prior -ge $noise) {
                        Write-Warning "$trial $metric p$percent increased from $prior to $now us"
                        $failures++
                    }
                }
            }
        }
        $results+=[pscustomobject]$r
        ConvertTo-Json -InputObject $results -Depth 5 | Set-Content results.json
    }
    if (!$TimingsOnly -and $cases -contains 'study') {
        & $Executable --audit
        if ($LASTEXITCODE) { throw 'Readback failed' }
        if ($Compare) {
            $parent=Split-Path -Parent $Compare
            foreach ($file in 'one.raw','two.raw','three.raw') {
                $metrics=& $Executable --diff (Join-Path $parent $file) $file
                if ($LASTEXITCODE -and $LASTEXITCODE -ne 3) { throw "$file missing or incompatible, use -TimingsOnly for numeric references" }
                if ($LASTEXITCODE) { Write-Warning "$file exceeds visual tolerance"; $failures++ }
                Write-Host "$file $metrics"
                $metrics | Set-Content "$file.diff.txt"
            }
        }
    }
} finally { Pop-Location }
if ($Suite -eq 'all') {
    & "$PSScriptRoot/renderer-frames.ps1" -Directory $dir
    foreach ($trial in $baseline.Keys) {
        if ($cases -notcontains $trial) { throw "Candidate omitted $trial" }
    }
}
if ($FailOnRegression -and $failures) { throw "$failures regressions" }
