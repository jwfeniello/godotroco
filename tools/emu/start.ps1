# Starts a separate PPSSPP for A/B work, with its own settings and memory stick.
param([Parameter(Mandatory)][string]$Iso, [int]$Port = 47800, [string]$Root = 'D:\ppsspp-ab',
      [string]$Exe = 'C:\Program Files\PPSSPP\PPSSPPWindows64.exe')
if (Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue) { "Port $Port is already in use."; exit }
# Two instances once crashed in the same second while this one loaded a save state, so never run beside another.
$other = Get-Process PPSSPP* -ErrorAction SilentlyContinue
if ($other) { "Another PPSSPP is open ($($other.Id -join ', ')). Close it yourself first; this script will not."; exit 1 }
New-Item -ItemType Directory -Force "$Root\memstick" | Out-Null
Start-Process $Exe -ArgumentList "--debugger=$Port", '--windowed', "--memstick=$Root\memstick", "--config=$Root\ppsspp.ini", "`"$((Resolve-Path -LiteralPath $Iso).Path)`""
