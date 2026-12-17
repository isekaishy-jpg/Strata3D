# Moving game scenes and Terrain Lab, with synchronous offscreen readback.
param([string]$Name='candidate',[string]$Compare='', [double]$Limit=15,[switch]$FailOnRegression)
$ErrorActionPreference='Stop'
if ($Name -notmatch '^[a-zA-Z0-9_-]+$') { throw 'Invalid benchmark name' }
$dir=Join-Path $PSScriptRoot "build/renderer/$Name"
New-Item -ItemType Directory -Force -Path $dir | Out-Null
if (!$env:STRATA_HOME) { $env:STRATA_HOME=(Resolve-Path "$PSScriptRoot/../strata").Path }
$compiler=Join-Path $env:STRATA_HOME 'target/release/strata.exe'
$baseline=@{}
if ($Compare) {
    foreach ($row in (Get-Content -LiteralPath $Compare -Raw | ConvertFrom-Json)) { $baseline[$row.trial]=$row }
}
$results=@()
foreach ($game in 'skytrail','tidebreak','terrain') {
    $exe=Join-Path $dir "$game.exe"
    $terrain=$game -eq 'terrain'
    $src=if ($terrain) { 'tools/src/terrain_lab.str' } else { 'src/render_bench.str' }
    $pkg=if ($terrain) { $PSScriptRoot } else { "$PSScriptRoot/games/$game" }
    Push-Location $pkg
    try {
        & $compiler build $src -o $exe
        if ($LASTEXITCODE) { throw "$game compilation failed" }
        if ($terrain) { $log=& $exe --perf } else { $log=& $exe }
        $code=$LASTEXITCODE
        $log | Set-Content "$dir/app-$game.log"
        if ($code) { throw "$game benchmark failed ($code)" }
    } finally { Pop-Location }
    if ($terrain) {
        foreach ($line in $log) {
            if ($line -match '^PERF_VIEW (\w+)' -or $line -match '^PERF_(FLIGHT) ') {
                $row=[ordered]@{trial="terrain-$($Matches[1])"; width=1280;height=720}
                foreach ($m in [regex]::Matches($line,'(\w+)=([0-9.]+)ms')) {
                    $row[$m.Groups[1].Value]=[math]::Round(1000*[double]$m.Groups[2].Value)
                }
                if ($row.trial -eq 'terrain-FLIGHT') {
                    if ($line -notmatch 'chunk_builds=(\d+)' -or [int]$Matches[1] -lt 1) { throw 'Terrain flight published no chunks' }
                    $row.published=[int]$Matches[1]
                }
                $results+=[pscustomobject]$row
            }
        }
    } else {
        $frames=@($log | Where-Object { $_ -match '^FRAME ' })
        if ($frames.Count -ne 120) { throw "$game expected 120 timed frames" }
        $row=[ordered]@{trial=$game;width=1920;height=1080}
        $i=0
        foreach ($label in 'gpu','frame','record') {
            $i++
            $us=@($frames | ForEach-Object { [int64]($_.Split(' ')[$i]) } | Sort-Object)
            $row["$($label)_med"]=$us[59]
            $row["$($label)_p95"]=$us[113]
            $row["$($label)_p99"]=$us[118]
        }
        $results+=[pscustomobject]$row
    }
}
if ($results.Count -ne 8) { throw 'Incomplete terrain results' }
ConvertTo-Json -InputObject $results | Set-Content "$dir/apps.json"
$failures=0
foreach ($row in $results) {
    Write-Host ($row | ConvertTo-Json -Compress)
    if (!$Compare) { continue }
    $old=$baseline[$row.trial]
    if (!$old -or $old.width -ne $row.width -or $old.height -ne $row.height) { throw "Missing or incompatible trial $($row.trial)" }
    foreach ($metric in ($old.psobject.Properties.Name -like '*_med')) {
        if ($null -eq $row.$metric) { throw "Missing $metric" }
        if ($row.$metric -gt $old.$metric*(1+$Limit/100) -and $row.$metric-$old.$metric -ge 5) {
            Write-Warning "$($row.trial) $metric increased from $($old.$metric) to $($row.$metric) us"
            $failures++
        }
    }
}
if ($FailOnRegression -and $failures) { throw "$failures regressions" }
