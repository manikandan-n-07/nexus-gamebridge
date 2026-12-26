param(
    [switch]$Elevated,
    [switch]$Restart
)

$ErrorActionPreference = "Stop"

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator
)
if ($Elevated -and -not $isAdmin) {
    $argList = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Elevated -Restart"
    Start-Process powershell.exe -Verb RunAs -Wait -ArgumentList $argList
    exit 0
}

function Resolve-PythonPaths {
    $pyCmd = Get-Command python -ErrorAction SilentlyContinue
    $pywCmd = Get-Command pythonw -ErrorAction SilentlyContinue

    $pyPath = if ($pyCmd) { $pyCmd.Source } else { $null }
    if ($pyPath -and ($pyPath -like "*\WindowsApps\python.exe")) {
        $real = & $pyPath -c "import sys; print(sys.executable)" 2>$null
        if ($real -and (Test-Path $real)) { $pyPath = $real.Trim() }
    }

    $pywPath = if ($pywCmd -and ($pywCmd.Source -notlike "*\WindowsApps\*")) {
        $pywCmd.Source
    } elseif ($pyPath) {
        $cand = Join-Path (Split-Path $pyPath) "pythonw.exe"
        if (Test-Path $cand) { $cand } else { $null }
    } else {
        $null
    }
    return @{ Python = $pyPath; Pythonw = $pywPath }
}

$paths = Resolve-PythonPaths
if (-not $paths.Pythonw) {
    Write-Error "pythonw.exe not found. Please ensure Python 3 is installed."
    exit 1
}

$scriptPyw = Join-Path $PSScriptRoot "nexus_bg_host.pyw"
$scriptPy = Join-Path $PSScriptRoot "nexus_bg_host.py"
$pidFile = Join-Path $env:APPDATA "NexusGameBridge\bg_host.pid"
$revFile = Join-Path $env:APPDATA "NexusGameBridge\bg_host.rev"

if ($paths.Python) {
    $expectedRev = (& $paths.Python $scriptPy --revision 2>$null | Out-String).Trim()
    $runningRev = if (Test-Path $revFile) { (Get-Content $revFile -Raw -ErrorAction SilentlyContinue).Trim() } else { "" }
    $statusPre = & $paths.Python $scriptPy --status 2>&1 | Out-String
    if (($statusPre -match "Background Host : RUNNING") -and ($Restart -or $Elevated -or ($runningRev -ne $expectedRev))) {
        & $paths.Python $scriptPy --stop | Out-Null
        Start-Sleep -Milliseconds 300
    }
}

Start-Process -FilePath $paths.Pythonw -ArgumentList "`"$scriptPyw`" --ensure" -WindowStyle Hidden
for ($i = 0; $i -lt 20; $i++) {
    Start-Sleep -Milliseconds 200
    if (Test-Path $pidFile) {
        $statusOut = & $paths.Python $scriptPy --status 2>&1 | Out-String
        if ($statusOut -match "Background Host : RUNNING" -and $statusOut -match "Background host listening") {
            Write-Host $statusOut.TrimEnd()
            if (-not $isAdmin) {
                $atsProc = Get-Process -Name "amtrucks","eurotrucks2" -ErrorAction SilentlyContinue
                if ($atsProc) {
                    Write-Host "[TIP] ATS/ETS2 detected: Gear +/- auto-switches to ViGEmBus XInput if game runs as Admin. Run with -Elevated for 1-9 keyboard keys." -ForegroundColor Yellow
                }
            }
            exit 0
        }
    }
}
& $paths.Python $scriptPy --status
