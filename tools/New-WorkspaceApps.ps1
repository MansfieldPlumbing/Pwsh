#requires -Version 7.7
param(
    [Parameter(Mandatory)][string]$PscPath,
    [Parameter(Mandatory)][string]$PowerPadPath,
    [Parameter(Mandatory)][string]$OutputDirectory
)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$dir=[IO.Directory]::CreateDirectory($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory))
$note=Join-Path $dir.FullName 'Notepad.canvas.ps1'
$demo=Join-Path $dir.FullName 'CanvasDemo.canvas.ps1'
$clip=Join-Path $dir.FullName 'Clipping.canvas.ps1'
foreach ($file in $note,$demo,$clip) { if (Test-Path -LiteralPath $file) { throw "Already exists: $file" } }
& "$PSScriptRoot/New-NotepadApp.ps1" -PscPath $PscPath -PowerPadPath $PowerPadPath -OutputPath $note
& "$PSScriptRoot/Test-NotepadApp.ps1" -AppPath $note
& "$PSScriptRoot/Test-GraphicsCanvas.ps1" -OutputPath $demo
[IO.File]::Copy((Join-Path $root 'scripts/probes/graphics/Clipping.canvas.ps1'),$clip)
Get-FileHash -LiteralPath $note,$demo,$clip
