# Instrumented runs only. Native paired timing has its own scripts.
param([string]$Name="profile23",[switch]$ReportOnly)
$ErrorActionPreference='Stop'
if($Name -notmatch '^[a-zA-Z0-9_-]+$' -or $env:VK_INSTANCE_LAYERS){throw "Use a simple directory name and disable validation"}
if(!$env:STRATA_HOME){$env:STRATA_HOME=(Resolve-Path "$PSScriptRoot/../strata").Path}
$compiler=Join-Path $env:STRATA_HOME 'target/release/strata.exe'
Push-Location $PSScriptRoot
try {
$d=Join-Path $PWD 'build/renderer/r23'
$p=Join-Path $d $Name
if(!$ReportOnly) {
if(Test-Path -LiteralPath $p){throw "Choose a fresh name to preserve existing results"}
New-Item -ItemType Directory -Force $p|Out-Null

& $compiler build examples/openpbr/src/openpbr_study.str -o "$p/Study.exe" *> "$p/build.log"; if($LASTEXITCODE){Get-Content "$p/build.log" -First 12;exit 1}
& $compiler build tools/src/effects_lab.str -o "$p/Effects.exe" *> "$p/buildfx.log"; if($LASTEXITCODE){Get-Content "$p/buildfx.log" -First 12;exit 1}
Push-Location $p;try{
if(Get-Command vulkaninfo -ErrorAction SilentlyContinue){vulkaninfo 2>$null | Select-String 'pipelineStatisticsQuery|timestampComputeAndGraphics|timestampPeriod|timestampValidBits|performanceCounterQueryPools|VK_KHR_performance_query|VK_KHR_pipeline_executable_properties|VK_EXT_memory_budget|runtimeDescriptorArray|descriptorBindingPartiallyBound|shaderSampledImageArrayNonUniformIndexing\s+|multiDrawIndirect|drawIndirectFirstInstance'|Set-Content caps.txt}
$watch=$null
if(Get-Command nvidia-smi -ErrorAction SilentlyContinue){$watch=Start-Process nvidia-smi -ArgumentList '--query-gpu=timestamp,utilization.gpu,utilization.memory,clocks.gr,clocks.mem,power.draw,memory.used','--format=csv,nounits','-lms','100','-f','samples.csv' -WindowStyle Hidden -PassThru}
try{
foreach ($case in 'study','forward','visibility','denoise','compute','gi-only','ao','reference','visible-water-split','filtered','panel','instances-edit','coverage'){
& ./Study.exe --stats $case *> "$case.log"; if($LASTEXITCODE){Get-Content "$case.log" -Tail 6;throw $case}
Move-Item -LiteralPath frames.csv -Destination "$case.csv" -Force}
& ./Effects.exe --present mixed --stats *> mixed.log; if($LASTEXITCODE){Get-Content mixed.log -Tail 6;throw 'mixed'};Copy-Item build/effects/mixed.csv mixed.csv
}finally{if($watch -and !$watch.HasExited){$watch.Kill();$watch.WaitForExit()}}

}finally{Pop-Location}
}
function Get-NearestRank($items,[string]$field,[double]$fraction) {
  $ordered=@($items|ForEach-Object {[double]$_.$field}|Sort-Object)
  $ordered[[math]::Ceiling($ordered.Count*$fraction)-1]
}
$summary=foreach($file in Get-ChildItem $p -Filter '*.csv' |Where-Object BaseName -notin 'samples','summary') {
  $key=$file.BaseName
  $all=@(Import-Csv -LiteralPath $file.FullName)
  if($all.Count -lt 144){throw "Incomplete $key"}
  $seen=@{}
  foreach($row in $all){
    if($seen.ContainsKey($row.frame) -or $row.gpu_valid -ne 'true'){throw "Invalid frame $key $($row.frame)"}
    $seen[$row.frame]=$true
  }
  $f=$all[24..143]
  $item=[ordered]@{case=$key}
  foreach($k in 'gpu_us','source_us','hierarchy_us','horizon_us','denoise_us','world_us','atlas_us','taa_us','record_us','acquire_us','fence_us','submit_us','present_us','fragments','vertices','passes','read_bytes','write_bytes','attachments','bindings','masked','standard','coat','advanced','layered','unlit'){
    $item[$k]=Get-NearestRank $f $k 0.50
  }
  $item['fragments_per_pixel']=[math]::Round($item.fragments/([double]$f[0].width*[double]$f[0].height),2)
  $worst=$f |Sort-Object { [long]$_.record_us + [long]$_.fence_us + [long]$_.acquire_us + [long]$_.present_us + [long]$_.submit_us } -Descending|Select-Object -First 1
  foreach($k in 'frame','record_us','visibility_us','acquire_us','fence_us','submit_us','present_us','gpu_us','world_us','overlay_us'){
    $item["tail_$k"]=$worst.$k
  }
  [pscustomobject]$item
}
$summary|Export-Csv "$p/summary.csv"
$summary|Format-Table case,gpu_us,source_us,horizon_us,world_us,fragments_per_pixel,tail_frame,tail_record_us,tail_fence_us,tail_present_us
foreach($key in 'mixed','study'){
  Select-String -Path "$p/$key.log" -Pattern '^(PASS |VIEW |IMPORT |COUNTERS )'|ForEach-Object {$_.Line}|Set-Content "$p/$key-trace.txt"
}
Get-FileHash "$p/Effects.exe","$p/Study.exe"|ForEach-Object {"$($_.Hash) $([IO.Path]::GetFileName($_.Path))"}|Set-Content "$p/binaries.txt"
} finally {Pop-Location}
