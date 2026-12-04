$ErrorActionPreference = "Stop"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
Set-Location $Root

function Invoke-Checked {
    param(
        [Parameter(Mandatory = $true)][string]$Executable,
        [Parameter(Mandatory = $true)][string[]]$Arguments
    )
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Executable failed with exit code $LASTEXITCODE"
    }
}

$WingetCommand = Get-Command winget.exe -ErrorAction SilentlyContinue
if (-not $WingetCommand) {
    throw "winget is required. Install App Installer, then run this script again."
}

$PythonLauncher = (Get-Command py.exe -ErrorAction SilentlyContinue).Source
if (-not $PythonLauncher) {
    $PythonLauncher = Join-Path $env:LOCALAPPDATA "Programs\Python\Launcher\py.exe"
}
if (-not (Test-Path -LiteralPath $PythonLauncher)) {
    throw "Python Launcher (py.exe) was not found."
}

Write-Output "Checking Python for the Windows 10/11 environment..."
& $PythonLauncher -3 -c "import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)" 2>$null
if ($LASTEXITCODE -ne 0) {
    Invoke-Checked $WingetCommand.Source @(
        "install", "--id", "Python.Python.3.15", "--version", "3.15.2",
        "--exact", "--scope", "user", "--silent",
        "--accept-source-agreements", "--accept-package-agreements", "--disable-interactivity"
    )
}
& $PythonLauncher -3 -c "import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)" 2>$null
if ($LASTEXITCODE -ne 0) {
    throw "Python 3.10 or newer is required for the Windows 10/11 build."
}

Write-Output "Creating or updating .venv-win..."
$WinPython = Join-Path $Root ".venv-win\Scripts\python.exe"
if (-not (Test-Path -LiteralPath $WinPython)) {
    Invoke-Checked $PythonLauncher @("-3", "-m", "venv", ".venv-win")
}
& $WinPython -c "import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)"
if ($LASTEXITCODE -ne 0) {
    throw ".venv-win uses an incompatible Python. Move it aside and rerun this script."
}
Invoke-Checked $WinPython @("-m", "pip", "install", "--upgrade", "pip")
Invoke-Checked $WinPython @("-m", "pip", "install", "PySide6", "Pillow", "pyinstaller")

Write-Output "Checking Python 3.8 for the Windows 7/8.1 environment..."
& $PythonLauncher -3.8 -c "import sys; sys.exit(0 if sys.version_info[:2] == (3, 8) else 1)" 2>$null
if ($LASTEXITCODE -ne 0) {
    Invoke-Checked $WingetCommand.Source @(
        "install", "--id", "Python.Python.3.8", "--version", "3.8.10",
        "--exact", "--scope", "user", "--silent",
        "--accept-source-agreements", "--accept-package-agreements", "--disable-interactivity"
    )
}
& $PythonLauncher -3.8 -c "import sys; sys.exit(0 if sys.version_info[:2] == (3, 8) else 1)" 2>$null
if ($LASTEXITCODE -ne 0) {
    throw "Python 3.8 is required for the Windows 7/8.1 build."
}

Write-Output "Creating or updating .venv-win7..."
$Win7Python = Join-Path $Root ".venv-win7\Scripts\python.exe"
if (-not (Test-Path -LiteralPath $Win7Python)) {
    Invoke-Checked $PythonLauncher @("-3.8", "-m", "venv", ".venv-win7")
}
& $Win7Python -c "import sys; sys.exit(0 if sys.version_info[:2] == (3, 8) else 1)"
if ($LASTEXITCODE -ne 0) {
    throw ".venv-win7 uses an incompatible Python. Move it aside and rerun this script."
}
Invoke-Checked $Win7Python @("-m", "pip", "install", "--upgrade", "pip<24.1")
Invoke-Checked $Win7Python @(
    "-m", "pip", "install", "PyQt5==5.15.11", "Pillow<11", "pyinstaller<6"
)

$DockerCommand = Get-Command docker.exe -ErrorAction SilentlyContinue
$DockerExe = if ($DockerCommand) {
    $DockerCommand.Source
} else {
    Join-Path $env:ProgramFiles "Docker\Docker\resources\bin\docker.exe"
}
if (-not (Test-Path -LiteralPath $DockerExe)) {
    Write-Output "Installing Docker Desktop..."
    Invoke-Checked $WingetCommand.Source @(
        "install", "--id", "Docker.DockerDesktop", "--exact", "--silent",
        "--accept-source-agreements", "--accept-package-agreements", "--disable-interactivity"
    )
}
if (-not (Test-Path -LiteralPath $DockerExe)) {
    throw "Docker CLI was not found after Docker Desktop installation."
}

& $DockerExe info --format "{{.ServerVersion}}" 2>$null
if ($LASTEXITCODE -ne 0) {
    $DockerDesktop = Join-Path $env:ProgramFiles "Docker\Docker\Docker Desktop.exe"
    if (-not (Test-Path -LiteralPath $DockerDesktop)) {
        throw "Docker Desktop is installed but its launcher was not found."
    }
    Write-Output "Starting Docker Desktop and waiting for the engine..."
    Start-Process -FilePath $DockerDesktop
    $DockerReady = $false
    for ($Attempt = 0; $Attempt -lt 60; $Attempt++) {
        Start-Sleep -Seconds 5
        & $DockerExe info --format "{{.ServerVersion}}" 2>$null
        if ($LASTEXITCODE -eq 0) {
            $DockerReady = $true
            break
        }
    }
    if (-not $DockerReady) {
        throw "Docker engine did not become ready within five minutes."
    }
}

Write-Output "Creating the Linux builder image..."
Invoke-Checked $DockerExe @(
    "build", "--tag", "mediacenter-linux-build:3.12",
    "--file", "linux-version\Dockerfile.build", "linux-version"
)

Write-Output "All three build environments are ready."
