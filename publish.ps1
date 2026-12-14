# Publishes the engine (the kit "strata3d" in engine/) to the Strata kit store, where the games,
# each its own project, find it through their [dependencies] strata3d = "<version>".
#
#   ./publish.ps1            install engine/'s current version; refused if that version is already
#                            installed with different contents (installed versions are immutable)
#   ./publish.ps1 -Replace   development: if the installed copy of this version differs, remove it
#                            and install the current sources in its place
#
# Release: bump `version` in engine/strata.toml, run ./publish.ps1, then update each game's
# [dependencies] to the new version.
param([switch]$Replace)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

Push-Location $PSScriptRoot
try {
    $compiler = $null
    if ($env:STRATA_HOME) { $compiler = Join-Path $env:STRATA_HOME 'target/release/strata.exe' }
    if (-not $compiler -or -not (Test-Path $compiler)) {
        $cmd = Get-Command strata.exe -ErrorAction SilentlyContinue
        if ($cmd) { $compiler = $cmd.Source } else { $compiler = Join-Path $HOME '.gemini/antigravity/scratch/strata/target/release/strata.exe' }
    }
    if (-not (Test-Path $compiler)) { throw "Compiler not found (set STRATA_HOME)." }

    # Strata writes progress to stderr; PowerShell 5.1 would turn that into terminating errors
    function Invoke-Strata { $ErrorActionPreference = 'Continue'; & $compiler @args 2>&1 | ForEach-Object { "$_" } }

    $manifest = Get-Content 'engine/strata.toml' -Raw
    $name = ([regex]::Match($manifest, '(?m)^name\s*=\s*"([^"]+)"')).Groups[1].Value
    $version = ([regex]::Match($manifest, '(?m)^version\s*=\s*"([^"]+)"')).Groups[1].Value
    $storeLine = (Invoke-Strata where | Where-Object { "$_" -match '^\s*store\s' } | Select-Object -First 1)
    if (-not $storeLine) { throw "Could not find the kit store (strata where)." }
    $store = ("$storeLine" -replace '^\s*store\s+', '').Trim()
    $installed = Join-Path $store "$name/$version"

    $out = Invoke-Strata kit install engine
    $code = $LASTEXITCODE
    $text = $out -join "`n"
    if ($code -ne 0 -or $text -match 'never replaced') {
        if (-not $Replace) { $out | ForEach-Object { Write-Host $_ }; throw "Engine $name $version not published (see above; -Replace swaps a changed development build)." }
        if (Test-Path $installed) { Remove-Item -Recurse -Force $installed }
        $out = Invoke-Strata kit install engine
        if ($LASTEXITCODE -ne 0) { $out | ForEach-Object { Write-Host $_ }; throw "Engine install failed." }
        Write-Host "Published $name $version (replaced the installed development build)"
    } else {
        Write-Host "Published $name $version"
    }
}
finally {
    Pop-Location
}
