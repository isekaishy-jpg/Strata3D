param([string]$Executable="build/renderer/r22/Effects.exe",[string]$Name="effects22",[switch]$MixedOnly)
$ErrorActionPreference="Stop"
if ($Name -notmatch '^[\w-]+$' -or $env:VK_INSTANCE_LAYERS) {throw "Run without validation"}
$exe=(Resolve-Path $Executable).Path
$dir=Join-Path $PSScriptRoot "build/renderer/$Name"
New-Item -ItemType Directory -Force $dir | Out-Null
Push-Location $dir
try {
    $results=@()
    foreach ($run in 1..3) {
        $modes=@('off','normal','high')
        if ($MixedOnly) {$modes=@('mixed')}
        if ($run -eq 2) {[array]::Reverse($modes)}
        foreach ($mode in $modes) {
            $n="$mode-$run"
            & $exe --present $mode *> "$n.log"
            if ($LASTEXITCODE) {throw "Failed $n"}
            $wall=@{}
            foreach ($line in Get-Content "$n.log") {
                if ($line -match '^wall (\d+) (\d+)$') {$wall[[int]$Matches[1]]=[long]$Matches[2]}
            }
            Move-Item "build/effects/$mode.csv" "$n.csv" -Force
            $src=@(Import-Csv "$n.csv")
            if ($src.Count -ne 144 -or $wall.Count -ne 146) {throw "Incomplete $n"}
            foreach ($i in 0..143) {
                if ([int]$src[$i].frame -ne ($i+1) -or $src[$i].gpu_valid -ne "true" -or $src[$i].presented -ne "true") {throw "Frame mismatch $n $i"}
                $src[$i] | Add-Member queued_us $wall[($i+1)]
            }
            foreach ($phase in 'all','glass','burst') {
                $range=switch ($phase) {'all' {24..143} 'glass' {24..63} 'burst' {64..143}}
                $row=[ordered]@{mode=$mode;run=$run;phase=$phase}
                foreach ($key in 'gpu_us','queued_us','record_us','simulation_us','acquire_us','fence_us','submit_us','present_us','pacing_us','world_us','alpha_us','alpha_sort_us','alpha_bytes','meter_us','lens_us','bloom_us','display_us','reserved_bytes') {
                    [long[]]$v=$src[$range].$key
                    [array]::Sort($v)
                    foreach ($p in 50,95,99) {$row["p${p}_$key"]=$v[[int][math]::Ceiling($p*$v.Count/100)-1]}
                }
                $results+=[pscustomobject]$row
                if ($phase -eq 'all') {"$n GPU $($row.p50_gpu_us) queued $($row.p50_queued_us)"}
            }
        }
    }
    $results | Export-Csv results.csv
} finally {Pop-Location}
