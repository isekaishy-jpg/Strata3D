# Reconstruct the measured window using actual submission IDs. The legacy
# loop samples the GPU when a flight slot is reused, two frames later.
param([Parameter(Mandatory)][string]$Directory)
$ErrorActionPreference='Stop'
$root=(Resolve-Path -LiteralPath $Directory).Path
$report=Get-Content -Raw -LiteralPath (Join-Path $root 'results.json') | ConvertFrom-Json
$summary=@()
foreach ($run in $report) {
    $trial=$run.trial
    if ($trial -notmatch '^[a-zA-Z0-9_-]+$') { throw 'Invalid trial' }
    $all=@(Import-Csv -LiteralPath (Join-Path $root "$trial.csv"))
    if ($all.Count -ne 144) { throw "$trial expected 24 warmup and 120 measured frames" }
    for ($i=0; $i -lt $all.Count; $i++) {
        $f=$all[$i]
        if ([long]$f.frame -ne $i+1 -or $f.gpu_valid -ne 'true' -or $f.presented -ne 'true') {
            throw "$trial has an incomplete submission at offset $i"
        }
        if ($i -lt 24) { continue }
        foreach ($key in 'plan','width','height','samples','displayW','displayH') {
            $column=@{displayW='display_w';displayH='display_h'}[$key]
            if (!$column) { $column=$key }
            if ([long]$f.$column -ne $run.$key) { throw "$trial changed $key at offset $i" }
        }
        foreach ($key in 'settings','device','view') {
            if ($f.$key -ne $all[24].$key) { throw "$trial changed $key at offset $i" }
        }
    }
    $rows=$all[24..143]
    $stats=[ordered]@{trial=$trial;first=25;last=144}
    foreach ($key in $rows[0].PSObject.Properties.Name) {
        if ($key -notmatch '(_us|_bytes)$|^(draws|mesh_draws|bindings|pipelines|dispatches|shadow_pixels|material_hits|rejected|evictions|heap_peak)$') { continue }
        [long[]]$values=$rows.$key
        [Array]::Sort($values)
        $stats[$key]=@($values[59],$values[113],$values[118])
    }
    $summary+=[pscustomobject]$stats
}
if (!$summary.Count) { throw 'No trials' }
ConvertTo-Json -InputObject $summary -Depth 4 | Set-Content -LiteralPath (Join-Path $root 'frames.json')
Write-Host "Verified $($summary.Count) frame timelines with 120 measured submissions each"
