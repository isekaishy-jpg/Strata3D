# Interleave independent launches. Each binary gets its own initially empty
# pipeline cache. Keep compiler output, validation and statistics off this run.
param([Parameter(Mandatory)][string]$Base,[Parameter(Mandatory)][string]$Candidate,
    [string]$Name='paired',[int]$Pairs=3,
    [string[]]$Cases=@('study','texture1','texture4','full','far-sky','far-water','simple','instances-edit','instances100k'))
$ErrorActionPreference='Stop'
if ($Pairs -lt 1 -or $Name -notmatch '^[a-zA-Z0-9_-]+$') { throw 'Invalid run parameters' }
$bin=@{base=(Resolve-Path $Base).Path;candidate=(Resolve-Path $Candidate).Path}
$out=Join-Path $PSScriptRoot "build/renderer/$Name"
$cache=Join-Path $out ([guid]::NewGuid().ToString())
$prior=$env:STRATA3D_CACHE
function Get-Median([long[]]$Values) {
    $s=@($Values | Sort-Object)
    return $s[[int][Math]::Floor($s.Count/2)]
}
$rows=@()
$summary=@()
New-Item -ItemType Directory -Force $out | Out-Null
Push-Location $out
try {
    foreach ($trial in $Cases) {
        if ($trial -notmatch '^[a-zA-Z0-9_-]+$') { throw 'Invalid trial' }
        $reference=$null
        for ($n=0; $n -lt $Pairs; $n++) {
            $order=if ($n%2) { 'candidate','base' } else { 'base','candidate' }
            foreach ($version in $order) {
                $id="$trial-$version-$n"
                $env:STRATA3D_CACHE=Join-Path $cache $version
                $log=& $bin[$version] --measure $trial
                $code=$LASTEXITCODE
                $log | Set-Content "$id.log"
                if ($code) { throw "$id failed ($code)" }
                if ($version -eq 'candidate') { Move-Item frames.csv "$id.csv" -Force }
                $row=[ordered]@{trial=$trial;build=$version;pair=$n}
                foreach ($line in $log) {
                    if ($line -match '^(.+?) us +p50=(\d+) p95=(\d+) p99=(\d+)$') {
                        $row[$Matches[1]]=@([long]$Matches[2],[long]$Matches[3],[long]$Matches[4])
                    } elseif ($line -match '^COUNTERS ') {
                        foreach ($m in [regex]::Matches($line,'(\w+)=(\d+)')) { $row[$m.Groups[1].Value]=[long]$m.Groups[2].Value }
                    }
                }
                if (!$row['GPU total']) { throw "Missing samples in $id" }
                if (!$reference) { $reference=$row }
                foreach ($k in 'width','height','samples','presentMode','triangles','filter','history','shadowViews','shadowTriangles','plan') {
                    if ($trial -in 'far-sky','far-water' -and $k -eq 'plan') { continue }
                    if ($row[$k] -ne $reference[$k]) { throw "$id changed $k" }
                }
                $rows+=[pscustomobject]$row
                ConvertTo-Json -InputObject $rows -Depth 4 | Set-Content raw.json
            }
        }
        foreach ($version in 'base','candidate') {
            $values=@($rows | Where-Object { $_.trial -eq $trial -and $_.build -eq $version })
            $r=[ordered]@{trial=$trial;build=$version;pairs=$Pairs}
            foreach ($m in 'GPU total','Queued frame','Draw preparation','CPU record','Surface source','Horizon AO + GI') {
                $r[$m]=@(foreach ($i in 0..2) { Get-Median @($values | ForEach-Object { $_.$m[$i] }) })
            }
            $summary+=[pscustomobject]$r
            Write-Host "$trial $version GPU $($r['GPU total'][0]) us"
        }
        ConvertTo-Json -InputObject $summary -Depth 4 | Set-Content paired.json
    }
} finally { Pop-Location; $env:STRATA3D_CACHE=$prior }
