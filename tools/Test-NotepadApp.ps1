#requires -Version 7.7
param([Parameter(Mandatory)][string]$AppPath)
$ErrorActionPreference='Stop'
$dir=[IO.Directory]::CreateTempSubdirectory('notepad-tests-')
$old=$env:PWSH_USER_SCRIPTS
$env:PWSH_USER_SCRIPTS=$dir.FullName
function Show-SoftKeyboard {}
function Add-CanvasRect {}
function Add-CanvasRoundRect {}
function Add-CanvasText($c,$text,$x,$y,$size,$color) { $colors.Add($color) }
function Measure-CanvasText($text,$size) { $size*0.6 }
$colors=[Collections.Generic.List[int]]::new()
try {
    $app=& $AppPath
    $s=$app.State
    function Draw-Note { & $app.Draw $s 1 1080 2100 }
    function Type-Note($text) {
        foreach ($ch in $text.ToCharArray()) {
            $key=if ($ch -eq "`n") {66} else {0}
            $null=& $app.Input $s @{Type='key';KeyCode=$key;Unicode=[int]$ch} 0 0
            if ($s.Message) {throw $s.Message}
        }
    }
    Draw-Note
    Type-Note ('$name = "Hello"'+"`n"+'# PowerPad')
    Draw-Note
    if ($s.Doc.LineCount() -ne 2 -or $colors -notcontains 0xff9cdcfe -or $colors -notcontains 0xff78b66a) {throw 'Lexer or line index'}
    & $s.Action $s 'Select all'
    & $s.Action $s Replace 'replaced'
    & $s.Action $s Undo
    & $s.Action $s Save 'example.ps1'
    & $s.Action $s New
    & $s.Action $s Open 'example.ps1'
    if ($s.Doc.GetText(0,5) -cne '$name' -or $s.Doc.Modified()) {throw 'File round trip'}
    foreach ($i in 0,1,2) {
        $null=& $app.Input $s @{Action=0;Pointers=1} (($i*1.47+0.2)*$s.Unit) 10
        Draw-Note
        if (!$s.Options.Count) { throw 'Missing menu' }
    }
    'PASS Notepad typing, PowerPad lexer, undo, save, new, reopen and File/Edit/View'
}
finally { $env:PWSH_USER_SCRIPTS=$old;$dir.Delete($true) }
