# Publishes the engine (the kit "strata3d" in engine/) to the Strata kit store, for projects that
# depend on an installed version: [dependencies] strata3d = "<version>". The bundled games don't
# need it; they use the engine from its folder as a dev dependency.
#
#   ./publish.ps1            install engine/'s current version; refused if that version is already
#                            installed with different contents (installed versions are immutable)
#   ./publish.ps1 -Replace   development: if the installed copy of this version differs, remove it
#                            and install the current sources in its place
#
# Release: bump `version` in engine/strata.toml and run ./publish.ps1. A game released against it
# replaces its [dev-dependencies] entry with [dependencies] strata3d = "<version>".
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

    $storeLine = (Invoke-Strata where | Where-Object { "$_" -match '^\s*store\s' } | Select-Object -First 1)
    if (-not $storeLine) { throw "Could not find the kit store (strata where)." }
    $store = ("$storeLine" -replace '^\s*store\s+', '').Trim()

    function Read-Field([string]$manifest, [string]$field) { ([regex]::Match($manifest, "(?m)^$field\s*=\s*""([^""]+)""")).Groups[1].Value }

    function Publish-Kit([string]$folder) {
        $manifest = Get-Content (Join-Path $folder 'strata.toml') -Raw
        $name = Read-Field $manifest 'name'
        $version = Read-Field $manifest 'version'
        $installed = Join-Path $store "$name/$version"
        $out = Invoke-Strata kit install $folder
        $code = $LASTEXITCODE
        if ($code -ne 0 -or (($out -join "`n") -match 'never replaced')) {
            if (-not $Replace) { $out | ForEach-Object { Write-Host $_ }; throw "$name $version not published (see above; -Replace swaps a changed development build)." }
            if (Test-Path $installed) { Remove-Item -Recurse -Force $installed }
            $out = Invoke-Strata kit install $folder
            if ($LASTEXITCODE -ne 0) { $out | ForEach-Object { Write-Host $_ }; throw "$name install failed." }
            Write-Host "Published $name $version (replaced the installed development build)"
        } else {
            Write-Host "Published $name $version"
        }
    }

    Publish-Kit 'engine'
}
finally {
    Pop-Location
}
