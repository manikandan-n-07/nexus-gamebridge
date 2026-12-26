$ErrorActionPreference = "Stop"
$scriptPy = Join-Path $PSScriptRoot "nexus_bg_host.py"
python $scriptPy --status
