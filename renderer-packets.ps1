# Three independent launches per path, reversing run order on the middle pair.
param([string]$Executable="build/renderer/r22/Study.exe",[string]$Name='r22-packets',[switch]$Sweep)
$ErrorActionPreference='Stop'
if ($Name -notmatch '^[\w-]+$' -or $env:VK_INSTANCE_LAYERS) { throw 'Use an isolated timing run without validation' }
$exe=(Resolve-Path $Executable).Path
$dir=Join-Path $PSScriptRoot "build/renderer/$Name"
New-Item -ItemType Directory -Force $dir | Out-Null
Push-Location $dir
try {
    $results=@()
    foreach($run in 0..2) {
        $paths=@('reference','1','index','compute','color-reference','color','color-index','color-compute')
        if ($Sweep) {
            $paths=@(foreach ($size in 'tiny','sparse','over','views','large') {
                foreach ($route in 'index','jobs','compute') {"$size-$route"}
            })
        }
        if ($run -eq 1) { [array]::Reverse($paths) }
        foreach ($path in $paths) {
            $id="$path-$run"
            & $exe --measure "instances-pair-$path" *> "$id.log"
            if ($LASTEXITCODE) {throw "Failed $id"}
            Move-Item frames.csv "$id.csv" -Force
            $csv=@(Import-Csv "$id.csv")
            if ($csv.Count -ne 144 -or @($csv | Where-Object gpu_valid -ne 'true').Count) {throw "Incomplete $id"}
            $row=[ordered]@{path=$path;run=$run}
            foreach($key in 'gpu_us','record_us','visibility_us','instance_bytes','remap_bytes','pose_bytes','mesh_draws','reserved_bytes') {
                [long[]]$col=$csv[24..143].$key
                [array]::Sort($col)
                $row[$key]=$col[59]
                $row["p95_$key"]=$col[113]
                $row["p99_$key"]=$col[118]
            }
            $line=Get-Content "$id.log" | Where-Object {$_ -match '^Queued frame us'}
            if ($line -notmatch 'p50=(\d+) p95=(\d+) p99=(\d+)') {throw "Missing queue timings $id"}
            $row.queued_us=[long]$Matches[1];$row.p95_queued_us=[long]$Matches[2];$row.p99_queued_us=[long]$Matches[3]
            if ($path.EndsWith('index') -and !$row.remap_bytes) {throw 'Index path fell back'}
            $results+=[pscustomobject]$row
            $results | Export-Csv results.csv
            "$id $($row.queued_us) us"
        }
    }
} finally {Pop-Location}
