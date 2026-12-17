# Re-run moving scenes in independent processes. The high-sample estimator
# has a different filter, so report its distance separately from parity.
param([string]$Executable='build/openpbr/OpenPbrStudy.exe',[string]$Name='sequence',[string]$Compare='',[switch]$Extended)
$ErrorActionPreference='Stop'
if ($Name -notmatch '^[a-zA-Z0-9_-]+$') { throw 'Invalid sequence name' }
$dir=Join-Path $PSScriptRoot "build/renderer/$Name/sequences"
if ($Compare) {
    $Compare=(Resolve-Path -LiteralPath $Compare).Path
    if ($Compare -eq $dir) { throw 'Candidate would overwrite reference sequence' }
}
$Executable=(Resolve-Path -LiteralPath $Executable).Path
function Measure-FrameDifference([string]$Left,[string]$Right,[bool]$Parity) {
    $value=& $Executable --diff $Left $Right
    $code=$LASTEXITCODE
    if ($code -ne 0 -and ($code -ne 3 -or $Parity)) { throw "Failed comparison of $Left and $Right ($code) $value" }
    if ($value -notmatch '^Capture peak=(\d+) changed=(\d+) mean=([\d.eE+-]+) alphaError=0$') { throw "Invalid pixel comparison $value" }
    return [pscustomobject]@{peak=[int]$Matches[1]; changed=[int]$Matches[2]; mean=[double]$Matches[3]}
}
$rows=@()
$trials=@('reference','study','denoise','interleaved')
if ($Extended) {$trials+=@('stable','filtered')}
foreach ($trial in $trials) {
    $out=Join-Path $dir $trial
    foreach ($pass in 'first','repeat') {
        $path=Join-Path $out $pass
        New-Item -ItemType Directory -Force -Path $path | Out-Null
        Push-Location $path
        try {
            & $Executable --audit $trial
            if ($LASTEXITCODE) { throw "Capture $trial $pass failed with code $LASTEXITCODE" }
        } finally { Pop-Location }
    }
    $previous=''
    foreach ($f in 'one.raw','two.raw','three.raw') {
        $frame="$out/first/$f"
        $replay=Measure-FrameDifference $frame "$out/repeat/$f" $true
        if ($replay.changed) { throw "$trial replay drifted at $f" }
        $reference=Measure-FrameDifference $frame "$dir/reference/first/$f" $false
        # A stale camera push block in bilateral composition raised the
        # denoised mean to 0.65+ versus 0.19-0.21 on the 2.2 route.
        if ($trial -eq 'denoise' -and $reference.mean -gt 0.30) {
            throw "Denoised lighting departed from the high-sample route at $f ($($reference.mean))"
        }
        $row=[ordered]@{trial=$trial; frame=$f; replay=$replay; highSample=$reference}
        if ($previous) {
            $row.motion=Measure-FrameDifference $frame $previous $false
            if ($row.motion.changed -lt 1000) { throw "Unexpected static frame $trial $f" }
        }
        if ($Compare -and $trial -notin @("stable","filtered")) { $row.baseline=Measure-FrameDifference $frame "$Compare/$trial/first/$f" $true }
        if ($trial -in @("stable","filtered")) {$row.standard=Measure-FrameDifference $frame "$dir/study/first/$f" $false}
        $rows+=[pscustomobject]$row
        $previous=$frame
    }
    Write-Host "Verified $trial"
}
ConvertTo-Json -InputObject $rows -Depth 5 | Set-Content "$dir/results.json"
# A successful numerical comparison can leave --diff status 3 in the
# caller. All unexpected statuses and failed gates throw above.
exit 0
