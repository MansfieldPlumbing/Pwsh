#requires -Version 7.7
# Lower the application's declarations in memory. Replay policy stays in the runspace.
param(
    [Parameter(Mandatory)][string] $PscPath,
    [string] $Source = "$PSScriptRoot/../scripts/graphics/Cube.ps1",
    [object[]] $Events = @(
        @(0,'down',260,260), @(80,'move',360,260), @(1080,'hold'),
        @(1200,'move',270,260), @(1220,'up',270,260), @(1600,'hold'),
        @(1700,'down',260,260), @(1780,'move',360,260), @(1850,'up',360,260), @(2200,'hold')
    ),
    [scriptblock] $Inspect
)
$ErrorActionPreference = 'Stop'
$api = & $PscPath -Mode Api
$doc = $api.OpenDocument((Resolve-Path -LiteralPath $Source).ProviderPath)
$entry = @($doc.Query('Declaration','PixelApp','',256) | Where-Object Target -is [Management.Automation.Language.TypeDefinitionAst])
if ($entry.Count -ne 1) { throw 'Expected one PixelApp class' }
$scope = $entry[0].Target.Parent.Parent
$names = [string[]]@($scope.EndBlock.Statements.Where({$_ -is [Management.Automation.Language.TypeDefinitionAst]}).Name)
$assembly = $api.LowerDeclarations($scope,$names)
$app = [Activator]::CreateInstance($assembly.GetType('PixelApp',$true))
$pixels = [int[]]::new(512*512)
$bytes = [byte[]]::new($pixels.Length*4)
$actions = @{down=0;move=2;up=1;cancel=3;hold=-1}
$clock = 0L
$active = $app.Frame($pixels,512,512,0.0)
foreach ($eventRow in $Events) {
    $time = [long]$eventRow[0]
    $kind = [string]$eventRow[1]
    if ($time -lt $clock -or !$actions.ContainsKey($kind)) { throw "Invalid gesture at $time ms" }
    while ($active -and $clock -lt $time) {
        $delta = [Math]::Min(16L,$time-$clock)
        $active = $app.Frame($pixels,512,512,$delta/1000.0)
        $clock += $delta
    }
    $clock = $time
    if ($kind -ne 'hold') {
        if ($eventRow.Count -lt 4 -and $kind -ne 'cancel') { throw "Missing point at $time ms" }
        $app.Pointer($actions[$kind],[int]$eventRow[4],[double]$eventRow[2],[double]$eventRow[3],$time)
        $active = $app.Frame($pixels,512,512,0.0)
    }
    if ($Inspect) { & $Inspect $app $pixels $time $kind }
    [Buffer]::BlockCopy($pixels,0,$bytes,0,$bytes.Length)
    [pscustomobject]@{TimeMs=$time;Action=$kind;Animating=$active;SHA256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))}
}
