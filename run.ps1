# Project runner for native Windows PowerShell.
# Usage: .\run.ps1 {setup|lint|build|validate|app|all}
# If scripts are blocked, run once: Set-ExecutionPolicy -Scope Process Bypass
param([Parameter(Position = 0)][string]$Command = "")

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
$Venv = ".venv"

function Show-Usage {
    @"
Usage: .\run.ps1 <command>

  setup     create the virtual environment, install requirements.txt and dbt packages
  lint      lint the SQL in models/ and tests/ with SQLFluff (run after build)
  build     dbt seed, dbt run, dbt test
  validate  dbt parse and mf validate-configs (semantic layer)
  app       start the Streamlit dashboard at http://127.0.0.1:8501
  all       setup, build, lint and validate (does not start the app)
"@
}

# Run a command and stop if it exits non-zero (PowerShell does not do this for native programs).
function Invoke-Checked {
    param([string]$Exe, [string[]]$Arguments)
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Exe $($Arguments -join ' ') failed with exit code $LASTEXITCODE" }
}

function Find-Python {
    foreach ($candidate in @(@("py", "-3"), @("python"), @("python3"))) {
        if (Get-Command $candidate[0] -ErrorAction SilentlyContinue) {
            $extra = @($candidate | Select-Object -Skip 1)
            & $candidate[0] @extra -c "import sys; sys.exit(sys.version_info < (3, 9))" 2>$null
            if ($LASTEXITCODE -eq 0) { return , $candidate }
        }
    }
    throw "Python 3.9 or newer is required but was not found on PATH."
}

function Get-VenvBin {
    if (Test-Path "$Venv\Scripts") { return "$Venv\Scripts" }
    return "$Venv\bin"
}

function Assert-Venv {
    if (-not (Test-Path $Venv)) { throw "No $Venv found. Run '.\run.ps1 setup' first." }
}

function Invoke-Setup {
    if (-not (Test-Path $Venv)) {
        $py = Find-Python
        $extra = @($py | Select-Object -Skip 1)
        Write-Host "Creating virtual environment with: $($py -join ' ')"
        Invoke-Checked $py[0] ($extra + @("-m", "venv", $Venv))
    }
    $python = Join-Path (Get-VenvBin) "python"
    Invoke-Checked $python @("-m", "pip", "install", "--quiet", "--upgrade", "pip")
    Invoke-Checked $python @("-m", "pip", "install", "--quiet", "-r", "requirements.txt")
    Invoke-Checked (Join-Path (Get-VenvBin) "dbt") @("deps")
    Write-Host "Setup complete."
}

function Invoke-Lint {
    Assert-Venv
    Invoke-Checked (Join-Path (Get-VenvBin) "sqlfluff") @("lint", "models", "tests")
}

function Invoke-Build {
    Assert-Venv
    $dbt = Join-Path (Get-VenvBin) "dbt"
    foreach ($step in "seed", "run", "test") { Invoke-Checked $dbt @($step) }
}

function Invoke-Validate {
    Assert-Venv
    $bin = Get-VenvBin
    Invoke-Checked (Join-Path $bin "dbt") @("parse")
    Invoke-Checked (Join-Path $bin "mf") @("validate-configs")
}

function Invoke-App {
    Assert-Venv
    # Host and port come from .streamlit/config.toml.
    Invoke-Checked (Join-Path (Get-VenvBin) "streamlit") @("run", "app/streamlit_app.py")
}

switch ($Command) {
    "setup"    { Invoke-Setup }
    "lint"     { Invoke-Lint }
    "build"    { Invoke-Build }
    "validate" { Invoke-Validate }
    "app"      { Invoke-App }
    "all"      { Invoke-Setup; Invoke-Build; Invoke-Lint; Invoke-Validate }
    default    { Show-Usage; if ($Command -ne "") { exit 1 } }
}
