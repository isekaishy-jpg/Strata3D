# Independent processes, fresh devices, and deliberate changes to history.
param([string]$Executable='build/openpbr/OpenPbrStudy.exe',[string]$Name='validation')
$ErrorActionPreference='Stop'
if ($Name -notmatch '^[a-zA-Z0-9_-]+$') { throw 'Invalid name' }
$exe=(Resolve-Path -LiteralPath $Executable).Path
$out=Join-Path $PSScriptRoot "build/renderer/$Name/regress"
New-Item -ItemType Directory -Force -Path $out | Out-Null
$groups=[ordered]@{
    study=@('far-control','far-sky','far-water')
    dry=@('dry-on','dry-off','dry-seeded-on','dry-seeded-off')
    'dry-kept-off'=@('dry-kept-on','dry-kept-seeded')
    'instances-pair-color-reference'=@('instances-pair-color','instances-pair-color-index','instances-pair-color-compute')
    buffers=@('buffers')
}
$results=@()
Push-Location $out
try {
    foreach ($key in $groups.Keys) {
        $reference=$null
        foreach ($trial in (@($key)+$groups[$key])) {
            $log=& $exe --audit $trial
            $code=$LASTEXITCODE
            $log | Set-Content "$trial.log"
            if ($code -or ($log -match 'VUID-|SYNC-HAZARD|Validation Error')) { throw "Audit failed for $trial ($code)" }
            $fields=@($log | Where-Object { $_ -match '^BUFFERS ' })
            if (($key -eq 'buffers' -or $key -like '*color*') -and $fields.Count -ne 3) { throw "Missing raw buffers for $trial" }
            $hashes=foreach ($raw in 'one.raw','two.raw','three.raw') { (Get-FileHash $raw).Hash }
            $evidence=($hashes+$fields) -join ' '
            if ($null -eq $reference) { $reference=$evidence }
            if ($reference -ne $evidence) { throw "Visual regression in $trial against $key" }
            $results+=[pscustomobject]@{trial=$trial;reference=$key;frames=$hashes;buffers=$fields}
            Write-Host "$trial matches $key"
        }
    }
    # Depth-tested environment composition changes the lighting plan.
    # Compare it against conventional forward within the standard 1-code gate.
    foreach ($kind in 'visible-sky','visible-water') {
        $normal=& $exe --audit $kind
        if ($LASTEXITCODE -or !($normal -match 'plan=2039 ') -or ($normal -match 'VUID-|SYNC-HAZARD|Validation Error')) { throw "Unexpected forward path for $kind" }
        foreach ($raw in 'one.raw','two.raw','three.raw') { Move-Item $raw "$kind-$raw" -Force }
        $split=& $exe --audit "$kind-split"
        if ($LASTEXITCODE -or !($split -match 'plan=4071 ') -or ($split -match 'VUID-|SYNC-HAZARD|Validation Error')) { throw "Unexpected hybrid path for $kind" }
        foreach ($raw in 'one.raw','two.raw','three.raw') {
            $diff=& $exe --diff "$kind-$raw" $raw
            if ($LASTEXITCODE) { throw "$kind split changed $raw ($diff)" }
            $results+=[pscustomobject]@{trial="$kind-split";reference=$kind;frame=$raw;diff=$diff}
        }
    }
    ConvertTo-Json -InputObject $results -Depth 4 | Set-Content results.json
} finally { Pop-Location }
