# One click: imports the game data from your own LocoRoco disc image (once), then starts the game.
#   Double-click "Play GodotRoco.bat", or: powershell -ExecutionPolicy Bypass -File tools\play.ps1 [-Iso path] [-Reimport]
param([string]$Iso = '', [switch]$Reimport, [switch]$NoLaunch)
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$Assets = Join-Path $Root 'local_assets'
$State = Join-Path $Assets '.play.json'          # Remembers the ISO, the tools found and what was imported.
Add-Type -AssemblyName System.Windows.Forms

function Say($text) { Write-Host "  $text" }
function Fail($text) {
	[System.Windows.Forms.MessageBox]::Show($text, 'GodotRoco', 'OK', 'Error') | Out-Null
	throw $text
}
function Ask($text) {
	return [System.Windows.Forms.MessageBox]::Show($text, 'GodotRoco', 'YesNo', 'Question') -eq 'Yes'
}
function Load-State {
	if (Test-Path $State) { try { return Get-Content $State -Raw | ConvertFrom-Json } catch {} }
	return [pscustomobject]@{}
}
function Save-State($s) {
	New-Item -ItemType Directory -Force $Assets | Out-Null
	$s | ConvertTo-Json | Set-Content -Encoding utf8 $State
}
function Set-Field($s, $name, $value) { $s | Add-Member -Force -NotePropertyName $name -NotePropertyValue $value }
function Can-Winget { return [bool](Get-Command winget -ErrorAction SilentlyContinue) }
function Refresh-Path {
	$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
}

# ---- Python 3.8 or newer -------------------------------------------------------------------------------
function Find-Python {
	foreach ($c in @(@('py', '-3'), @('python'), @('python3'))) {
		if (-not (Get-Command $c[0] -ErrorAction SilentlyContinue)) { continue }
		try {
			$v = & $c[0] @($c[1..9] + @('-c', 'import sys; print(sys.version_info >= (3, 8))')) 2>$null
			if ("$v".Trim() -eq 'True') { return ,$c }
		} catch {}
	}
	return $null
}

# ---- Godot 4 ----------------------------------------------------------------------------------------------
function Find-Godot($s) {
	if ($s.godot -and (Test-Path $s.godot)) { return $s.godot }
	if ($env:GODOT -and (Test-Path $env:GODOT)) { return $env:GODOT }
	$places = @("$Root\godot", "$Root\..\Godot", 'D:\Godot', 'C:\Godot', "$env:USERPROFILE\Godot", "$env:USERPROFILE\Downloads",
		"$env:LOCALAPPDATA\Programs", "$env:ProgramFiles", "$env:LOCALAPPDATA\Microsoft\WinGet\Packages", "$env:USERPROFILE\scoop\apps")
	foreach ($p in $places) {
		if (-not (Test-Path $p)) { continue }
		$hit = Get-ChildItem $p -Recurse -Depth 3 -Filter 'Godot_v4*_win64.exe' -ErrorAction SilentlyContinue |
			Where-Object { $_.Name -notmatch 'console' } | Sort-Object Name -Descending | Select-Object -First 1
		if ($hit) { return $hit.FullName }
	}
	$cmd = Get-Command godot -ErrorAction SilentlyContinue
	if ($cmd) { return $cmd.Source }
	return $null
}

Write-Host ''
Write-Host 'GodotRoco'
$s = Load-State

# The tools. Missing ones can be installed with winget if the user agrees.
$py = Find-Python
if (-not $py) {
	if ((Can-Winget) -and (Ask "Python 3 is needed once, to read the game data from your disc image.`n`nInstall it now with winget?")) {
		winget install --id Python.Python.3.12 -e --accept-source-agreements --accept-package-agreements | Out-Host
		Refresh-Path
		$py = Find-Python
	}
	if (-not $py) { Fail 'Python 3 was not found. Install it from https://www.python.org and run this again.' }
}
$godot = Find-Godot $s
if (-not $godot) {
	if ((Can-Winget) -and (Ask "Godot 4 was not found.`n`nInstall it now with winget? (No: you can point to Godot_v4.x_win64.exe yourself.)")) {
		winget install --id GodotEngine.GodotEngine -e --accept-source-agreements --accept-package-agreements | Out-Host
		Refresh-Path
		$godot = Find-Godot $s
	}
	if (-not $godot) {
		$pick = New-Object System.Windows.Forms.OpenFileDialog
		$pick.Title = 'Where is Godot 4? (Godot_v4.x_win64.exe)'
		$pick.Filter = 'Godot|Godot*.exe|All programs|*.exe'
		if ($pick.ShowDialog() -eq 'OK') { $godot = $pick.FileName }
	}
	if (-not $godot) { Fail 'Godot 4 is needed to run the game. Get it from https://godotengine.org and run this again.' }
}
Set-Field $s 'godot' $godot
Say "Godot: $godot"

# The game data, once per disc image.
$done = $s.imported -and (Test-Path (Join-Path $Assets 'levels')) -and (Test-Path (Join-Path $Assets 'scenery'))
if ($Reimport -or -not $done) {
	if (-not $Iso) { $Iso = $s.iso }
	if (-not $Iso -or -not (Test-Path $Iso)) {
		$pick = New-Object System.Windows.Forms.OpenFileDialog
		$pick.Title = 'Choose your own LocoRoco (USA) disc image (.iso)'
		$pick.Filter = 'PSP disc image (*.iso)|*.iso'
		if ($pick.ShowDialog() -ne 'OK') { Fail 'No disc image was chosen.' }
		$Iso = $pick.FileName
	}
	$Iso = (Resolve-Path -LiteralPath $Iso).Path
	if ((Get-Item -LiteralPath $Iso).Length -lt 50MB) { Fail "That file is too small to be a disc image:`n$Iso" }
	Set-Field $s 'iso' $Iso
	Save-State $s
	$ffmpeg = [bool](Get-Command ffmpeg -ErrorAction SilentlyContinue)
	if (-not $ffmpeg -and (Can-Winget) -and (Ask "ffmpeg is needed once, to convert the music and sounds.`n`nInstall it now with winget? (No: the game runs without sound.)")) {
		winget install --id Gyan.FFmpeg -e --accept-source-agreements --accept-package-agreements | Out-Host
		Refresh-Path
		$ffmpeg = [bool](Get-Command ffmpeg -ErrorAction SilentlyContinue)
	}
	$steps = @(@('import_local_assets.py', 'textures and levels'), @('import_scenery.py', 'scenery and characters'))
	if ($ffmpeg) { $steps += ,@('import_audio.py', 'music and sounds') } else { Say 'ffmpeg not found: skipping sound.' }
	$t = 1
	foreach ($step in $steps) {
		Say "[$t/$($steps.Count)] Reading $($step[1]) from the disc image..."
		& $py[0] @($py[1..9] + @((Join-Path $PSScriptRoot $step[0]), $Iso)) | Out-Host
		if ($LASTEXITCODE -ne 0) { Fail "Reading $($step[1]) failed (see the window for details).`n`nIs this the USA LocoRoco disc image?`n$Iso" }
		$t++
	}
	Set-Field $s 'imported' (Get-Date -Format s)
	Set-Field $s 'sound' $ffmpeg
	Save-State $s
	Say 'Game data ready.'
}
Save-State $s

# Godot keeps its own cache in .godot; make it on the first start, so the game opens straight away.
if (-not (Test-Path (Join-Path $Root '.godot'))) {
	Say 'Preparing the project for Godot (first start only)...'
	$console = $godot -replace '_win64\.exe$', '_win64_console.exe'
	$runner = if (Test-Path $console) { $console } else { $godot }
	& $runner --headless --path $Root --import 2>&1 | Out-Null
}
if ($NoLaunch) { Say 'Ready (not started: -NoLaunch).'; exit 0 }
Say 'Starting the game.'
Start-Process -FilePath $godot -ArgumentList @('--path', "`"$Root`"")
