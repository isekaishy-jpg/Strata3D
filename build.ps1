param(
    [ValidateSet("build", "run", "test", "preview")]
    [string]$Action = "build",
    [switch]$DebugBuild
)

$ErrorActionPreference = "Stop"
$compiler = $null
if ($env:STRATA_HOME) {
    $candidate = Join-Path $env:STRATA_HOME "target/release/strata.exe"
    if (Test-Path -LiteralPath $candidate) { $compiler = $candidate }
}
if (!$compiler) {
    $command = Get-Command strata.exe -ErrorAction SilentlyContinue
    if ($command) { $compiler = $command.Source }
}
if (!$compiler -and !$env:STRATA_HOME) {
    $candidate = Join-Path $HOME ".gemini/antigravity/scratch/strata/target/release/strata.exe"
    if (Test-Path -LiteralPath $candidate) { $compiler = $candidate }
}
if (!$compiler) { throw "Set STRATA_HOME to a built Strata checkout or put strata.exe on PATH." }

$arguments = @($Action)
if ($Action -eq "preview") { $arguments = @("run", "src/snapshot.str") }
if ($DebugBuild) { $arguments += "--debug" }
Push-Location $PSScriptRoot
try {
    & $compiler @arguments
    if ($LASTEXITCODE -ne 0) { throw "Strata exited with code $LASTEXITCODE." }
} finally {
    Pop-Location
}
