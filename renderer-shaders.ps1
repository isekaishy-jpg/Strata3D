# Use after building Observatory. The comparison uses uninstrumented
# frames. Timestamp probes and Vulkan validation run separately.
param([string]$Executable="$PSScriptRoot/build/observatory/Observatory.exe",
      [string]$Output="$PSScriptRoot/build/renderer/shader-audit",
      [switch]$Reuse,[switch]$SkipValidation)
$ErrorActionPreference='Stop'
function Get-MedianMs($Block,[string]$Metric) {
    $values=@($Block | ForEach-Object {[double]$_.$Metric} | Sort-Object)
    $n=$values.Count
    if (!$n) {throw 'Empty timing interval'}
    ($values[[int][math]::Floor(($n-1)/2)]+$values[[int][math]::Floor($n/2)])/2000
}
function Get-ShaderFrames([string]$Name,[string]$Mode,[bool]$Validate) {
    $dir=Join-Path $Output $Name
    $log=Join-Path $dir 'run.log'
    if (!$Reuse) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        $old=$env:VK_INSTANCE_LAYERS
        $sync=$env:VK_LAYER_VALIDATE_SYNC
        Push-Location $dir
        try {
            $env:VK_INSTANCE_LAYERS=if($Validate){'VK_LAYER_KHRONOS_validation'}else{$null}
            $env:VK_LAYER_VALIDATE_SYNC=if($Validate){'1'}else{$null}
            & $Executable "--$Mode" *> $log
            if ($LASTEXITCODE) {throw "$Mode exited $LASTEXITCODE. See $log"}
        } finally {
            $env:VK_INSTANCE_LAYERS=$old
            $env:VK_LAYER_VALIDATE_SYNC=$sync
            Pop-Location
        }
    }
    if (Select-String -Path $log -Pattern 'VUID-|SYNC-HAZARD|Validation Error') {throw "Validation failed in $log"}
    $frames=@(Import-Csv (Join-Path $dir 'frames.csv'))
    if (!$frames.Count -or ($frames | Where-Object {$_.gpu_valid -ne 'true' -or $_.width -ne '2560' -or $_.height -ne '1440'})) {
        throw "Missing native 1440p timestamps in $dir"
    }
    return $frames
}
if (!$Reuse) {$Executable=(Resolve-Path $Executable).Path}
$Output=[IO.Path]::GetFullPath($Output)
$matrix=Get-ShaderFrames matrix shader-matrix (!$SkipValidation)
$marks=@(Select-String '^matrix ' (Join-Path $Output 'matrix/run.log'))
if ($marks.Count -ne 24) {throw 'Incomplete settings matrix'}
$checks=foreach ($entry in $marks) {
    $tag,$pose,$slot,$mode,$start=$entry.Line.Split(' ')
    if ($pose -notin 'door','lamp','inland','dock' -or $slot -notmatch '^[0-5]$' -or
        [int]$mode -ne @(0,1,3,2,0,3)[[int]$slot] -or [int]$start+12 -gt $matrix.Count) {throw "Invalid settings block $($entry.Line)"}
    $rows=$matrix[([int]$start+4)..([int]$start+11)]
    if ($rows.Count -ne 8 -or ($rows | Where-Object {$_.hybrid -ne 'true' -or $_.forward_us -ne '0' -or $_.seeded -ne 'true'})) {
        throw "Unexpected shading path for $pose, slot $slot"
    }
    if ($slot -in '4','5') {
        $prior=if ($slot -eq '4') {'0'}else{'2'}
        $a=Get-FileHash (Join-Path $Output "matrix/$pose-$prior.png")
        $b=Get-FileHash (Join-Path $Output "matrix/$pose-$slot.png")
        if ($a.Hash -ne $b.Hash) {throw "Unstable repeat capture for $pose, slot $slot"}
    }
    [pscustomobject]@{camera=$pose;slot=$slot;ao=([int]$mode -band 1) -ne 0;gi=([int]$mode -band 2) -ne 0
        gpu_ms=Get-MedianMs $rows gpu_us;source_ms=Get-MedianMs $rows source_us;horizon_ms=Get-MedianMs $rows horizon_us}
}
if (@($checks | Group-Object camera,slot).Count -ne 24) {throw 'Repeated settings case'}
$checks | Export-Csv (Join-Path $Output 'settings.csv')
foreach ($name in 'native','families') {
    $detail=$name -eq 'families'
    $mode=if ($detail) {'shader-families'}else{'shader-bench'}
    $rows=Get-ShaderFrames $name $mode $false
    $log=Get-Content (Join-Path $Output "$name/run.log")
    $marks=@(Select-String '^block ' (Join-Path $Output "$name/run.log"))
    if ($marks.Count -ne 24) {throw 'Both traversal orders are required'}
    $report=foreach ($i in 0..11) {
        $result=[ordered]@{}
        foreach ($index in @($i,(23-$i))) {
            $shot=$log[$marks[$index].LineNumber].Split(',')[0]
            if ($result.camera -and $result.camera -ne $shot) {throw 'Mismatched routes'}
            $result.camera=$shot
            $end=if ($index -eq 23) {$rows.Count}else{[int]$marks[$index+1].Line.Split(' ')[2]}
            $start=[int]$marks[$index].Line.Split(' ')[2]
            if ($start -lt 0 -or $end -gt $rows.Count -or $end-$start -lt 18 -or
                $log[$marks[$index].LineNumber].Split(',')[-1] -ne 'true') {throw "Incomplete capture at $shot"}
            $samples=$rows[($end-18)..($end-1)]
            if ($detail -and ($samples | Where-Object {$_.family_valid -ne 'true'})) {throw "Invalid family timing at $shot"}
            foreach ($metric in 'gpu','depth_seed','source','horizon','compose','forward','water','masked','standard','layered','coat','advanced','unlit') {
                if (!$detail -and $metric -in 'masked','standard','layered','coat','advanced','unlit') {continue}
                $key=$metric+'_ms'
                $result[$key]+=(Get-MedianMs $samples ($metric+'_us'))/2
            }
            if ($detail) {
                $result.woody_draws=$samples[-1].woody_draws
                $result.woody_instances=$samples[-1].woody_instances
            }
        }
        if ($detail) {
            $a=Get-FileHash (Join-Path $Output "native/$shot.png")
            $b=Get-FileHash (Join-Path $Output "families/$shot.png")
            if ($a.Hash -ne $b.Hash) {throw "Family instrumentation changed the image at $shot"}
        }
        foreach ($key in @($result.Keys)) {
            if ($key.EndsWith('_ms')) {$result[$key]=[math]::Round($result[$key],5)}
        }
        [pscustomobject]$result
    }
    if (@($report | Group-Object camera).Count -ne 12) {throw 'Repeated camera'}
    $report | Export-Csv (Join-Path $Output "$name.csv")
    $report | Format-Table
}
