# Hash normalized source rather than local checkout paths or Git line endings.
function Get-ShaderDigest {
    $items=Get-ChildItem -LiteralPath $PSScriptRoot -Recurse -File |
        Where-Object { $_.Extension -in '.glsl','.frag','.vert','.comp','.ps1' } | Sort-Object FullName
    $source=foreach ($file in $items) {
        $file.FullName.Substring($PSScriptRoot.Length).Replace('\','/')
        [IO.File]::ReadAllText($file.FullName).Replace("`r`n","`n")
    }
    $sha=[Security.Cryptography.SHA256]::Create()
    try {
        $bytes=[Text.Encoding]::UTF8.GetBytes(($source -join "`n"))
        return [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','')
    } finally { $sha.Dispose() }
}
function Test-ShaderGeneration {
    $module=Join-Path $PSScriptRoot '../engine/src/gpu/shaders.str'
    $stamp=Get-Content -LiteralPath $module -TotalCount 2
    if ($stamp[1] -ne "// Inputs SHA256 $(Get-ShaderDigest)") { throw 'Stale shader module. Run ./shaders/build.ps1' }
}
