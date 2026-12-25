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
$WinVenv = Join-Path $Root ".venv-win"
$WinPython = Join-Path $WinVenv "Scripts\python.exe"
if (-not (Test-Path -LiteralPath $WinPython)) {
    Invoke-Checked $PythonLauncher @("-3", "-m", "venv", $WinVenv)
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
$Win7Venv = Join-Path $Root ".venv-win7"
$Win7Python = Join-Path $Win7Venv "Scripts\python.exe"
if (-not (Test-Path -LiteralPath $Win7Python)) {
    Invoke-Checked $PythonLauncher @("-3.8", "-m", "venv", $Win7Venv)
}
& $Win7Python -c "import sys; sys.exit(0 if sys.version_info[:2] == (3, 8) else 1)"
if ($LASTEXITCODE -ne 0) {
    throw ".venv-win7 uses an incompatible Python. Move it aside and rerun this script."
}
Invoke-Checked $Win7Python @("-m", "pip", "install", "--upgrade", "pip<24.1")
Invoke-Checked $Win7Python @(
    "-m", "pip", "install", "PyQt5==5.15.11", "Pillow<11", "pyinstaller<6"
)

function Find-DockerCli {
    $command = Get-Command docker.exe -ErrorAction SilentlyContinue
    if ($command) {
        return $command.Source
    }
    $candidates = @(
        (Join-Path $env:ProgramFiles "Docker\Docker\resources\bin\docker.exe"),
        (Join-Path $env:LOCALAPPDATA "Programs\DockerDesktop\resources\bin\docker.exe")
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return $candidate
        }
    }
    return $null
}

function Find-DockerDesktop {
    $candidates = @(
        (Join-Path $env:ProgramFiles "Docker\Docker\Docker Desktop.exe"),
        (Join-Path $env:LOCALAPPDATA "Programs\DockerDesktop\Docker Desktop.exe"),
        (Join-Path $env:LOCALAPPDATA "Programs\DockerDesktop\frontend\Docker Desktop.exe")
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return $candidate
        }
    }
    return $null
}

$DockerExe = Find-DockerCli
$DockerDesktop = Find-DockerDesktop
if (-not $DockerExe -and -not $DockerDesktop) {
    Write-Output "Installing Docker Desktop..."
    Invoke-Checked $WingetCommand.Source @(
        "install", "--id", "Docker.DockerDesktop", "--exact", "--silent",
        "--accept-source-agreements", "--accept-package-agreements", "--disable-interactivity"
    )
    $DockerExe = Find-DockerCli
    $DockerDesktop = Find-DockerDesktop
}
if (-not $DockerExe) {
    throw "Docker Desktop is present, but its Docker CLI was not found."
}

& $DockerExe info --format "{{.ServerVersion}}" 2>$null
if ($LASTEXITCODE -ne 0) {
    if (-not $DockerDesktop) {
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
$Dockerfile = Join-Path $Root "linux-version\Dockerfile.build"
$DockerContext = Join-Path $Root "linux-version"
Invoke-Checked $DockerExe @(
    "build", "--tag", "mediacenter-linux-build:3.12",
    "--file", $Dockerfile, $DockerContext
)

Write-Output "All three build environments are ready."
