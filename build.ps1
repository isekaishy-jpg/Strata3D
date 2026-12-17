param(
    [ValidateSet("build", "run", "test", "publish", "preview", "gpu", "ui-bench", "lab", "lab-build", "lab-preview", "lab-bench", "mesh-bench", "workshop", "workshop-build", "workshop-preview", "tide", "tide-build", "tide-preview", "tide-check", "bay", "bay-build", "bay-preview", "spatial-bench", "bake", "bake-s3d", "export-glb", "meshopt-bench", "workshop-package")]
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

# Layout: the repository root is the engine workspace (engine/ = the kit "strata3d", tools/), and
# every game under games/ is a project of its own that uses the engine from its folder
# ([dev-dependencies] strata3d = "../../engine"), so an engine edit reaches every game with nothing
# to publish. Game actions run inside the game's folder. A game absent from the checkout is reported.
# "publish" installs the engine into the kit store, for projects that depend on a released version.
$root = $PSScriptRoot
$profileDir = if ($DebugBuild) { "debug" } else { "release" }
$dbg = @(); if ($DebugBuild) { $dbg = @("--debug") }

function Invoke-Strata([string[]]$cmd) {
    # The compiler reports progress on stderr. When the caller redirects output (renderer-check.ps1
    # does), Windows PowerShell turns each stderr line into an error, which "Stop" would make fatal.
    # Failure is decided by the exit code below.
    $previous = $ErrorActionPreference; $ErrorActionPreference = "Continue"
    try { & $compiler @cmd } finally { $ErrorActionPreference = $previous }
    if ($LASTEXITCODE -ne 0) { throw "strata $($cmd -join ' ') exited with code $LASTEXITCODE." }
}
function Publish-Engine {
    powershell -ExecutionPolicy Bypass -File (Join-Path $root "publish.ps1") -Replace
    if ($LASTEXITCODE -ne 0) { throw "Publishing the engine failed." }
}
function In-Game([string]$game, [scriptblock]$work) {
    $dir = Join-Path $root "games/$game"
    if (-not (Test-Path (Join-Path $dir "strata.toml"))) { throw "games/$game is not in this checkout." }
    Push-Location $dir
    try { & $work } finally { Pop-Location }
}
function Present-Games { Get-ChildItem (Join-Path $root "games") -Directory | Where-Object { Test-Path (Join-Path $_.FullName "strata.toml") } | ForEach-Object { $_.Name } }
function Game-Exe([string]$game, [string]$file, [string]$exe) {
    $dest = Join-Path $root "build/$profileDir"
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    In-Game $game { Invoke-Strata (@("build", "src/$file", "--gui", "-o", (Join-Path $dest $exe)) + $dbg) }
}

# program actions: game folder and file
$programs = @{
    "preview" = @("skytrail", "snapshot.str"); "ui-bench" = @("tidebreak", "ui_bench.str")
    "lab" = @("lab", "lab.str"); "lab-bench" = @("lab", "lab_bench.str"); "lab-preview" = @("lab", "lab_preview.str")
    "mesh-bench" = @("lab", "mesh_bench.str"); "workshop" = @("workshop", "workshop.str")
    "workshop-preview" = @("workshop", "workshop_preview.str"); "tide" = @("tidebreak", "tide.str")
    "tide-preview" = @("tidebreak", "tide_preview.str"); "tide-check" = @("tidebreak", "tide_check.str")
    "bay" = @("bay", "bay.str"); "bay-preview" = @("bay", "bay_preview.str"); "bake" = @("workshop", "bake.str")
    "bake-s3d" = @("workshop", "bake_s3d.str"); "export-glb" = @("workshop", "export_glb.str")
    "meshopt-bench" = @("workshop", "meshopt_bench.str")
}
$exes = @{ "lab-build" = @("lab", "lab.str", "MaterialLab.exe"); "tide-build" = @("tidebreak", "tide.str", "Tidebreak.exe")
           "bay-build" = @("bay", "bay.str", "MaintenanceBay.exe"); "workshop-build" = @("workshop", "workshop.str", "Workshop.exe") }

Push-Location $root
try {
    switch ($Action) {
        "publish" { Publish-Engine }
        "build" {
            Invoke-Strata (@("build") + $dbg)                      # the engine workspace: engine + tools
            foreach ($g in Present-Games) { In-Game $g { Invoke-Strata (@("build") + $dbg) } }
        }
        "test" {
            Invoke-Strata (@("test") + $dbg)                       # engine and tools tests
            foreach ($g in Present-Games) { In-Game $g { Invoke-Strata (@("test") + $dbg) } }
        }
        "run" { In-Game "skytrail" { Invoke-Strata (@("run") + $dbg) } }
        "spatial-bench" { Invoke-Strata (@("run", "tools/src/spatial_bench.str") + $dbg) }
        "gpu" {
            # Hardware and window checks: the engine's UI overlay check, then each present game's own
            Invoke-Strata (@("run", "tools/src/ui_check.str") + $dbg)
            $checks = @{ "skytrail" = @("skytrail_gpu_check.str", "skytrail_window_check.str")
                         "lab" = @("lab_gpu_check.str", "lab_window_check.str"); "workshop" = @("workshop_window_check.str") }
            foreach ($g in @("skytrail", "lab", "workshop")) {
                if (-not (Test-Path (Join-Path $root "games/$g/strata.toml"))) { Write-Host "skipping games/$g GPU checks (not in this checkout)"; continue }
                foreach ($f in $checks[$g]) { In-Game $g { Invoke-Strata (@("run", "src/$f") + $dbg) } }
            }
        }
        "workshop-package" {
            Game-Exe "workshop" "workshop.str" "Workshop.exe"
            $dest = Join-Path $root "build/$profileDir"
            if (-not $DebugBuild) { Copy-Item -LiteralPath "$dest/Workshop.exe" -Destination (Join-Path $root "build/Workshop.exe") -Force }
            # Stage a clean set of sample names without touching existing user exports.
            $stage = Join-Path $dest ("samples-" + [Guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory -Path $stage | Out-Null
            In-Game "workshop" { Invoke-Strata @("build", "src/bake.str", "-o", "$stage/bake.exe") }
            Push-Location $stage
            try {
                & .\bake.exe
                if ($LASTEXITCODE) { throw "Could not export the sample assets." }
                Rename-Item -LiteralPath exports -NewName samples
            } finally { Pop-Location }
            Compress-Archive -LiteralPath "$dest/Workshop.exe", "$stage/samples", (Join-Path $root "docs/Workshop.txt") -DestinationPath "$dest/Strata3D-Workshop.zip" -Force
        }
        default {
            if ($exes.ContainsKey($Action)) {
                $e = $exes[$Action]
                Game-Exe $e[0] $e[1] $e[2]
                if ($Action -eq "workshop-build" -and -not $DebugBuild) { Copy-Item -LiteralPath (Join-Path $root "build/release/Workshop.exe") -Destination (Join-Path $root "build/Workshop.exe") -Force }
            } elseif ($programs.ContainsKey($Action)) {
                $p = $programs[$Action]
                # Previews save screenshots under the game's docs folder, which is ignored and may not exist yet.
                if ($Action -like "*preview") { New-Item -ItemType Directory -Force -Path (Join-Path $root "games/$($p[0])/docs") | Out-Null }
                In-Game $p[0] { Invoke-Strata (@("run", "src/$($p[1])") + $dbg) }
            } else { throw "Unknown action $Action" }
        }
    }
} finally {
    Pop-Location
}
