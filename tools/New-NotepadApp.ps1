#requires -Version 7.7
param([Parameter(Mandatory)][string]$PowerPadPath,[Parameter(Mandatory)][string]$PscPath,[Parameter(Mandatory)][string]$OutputPath)
$ErrorActionPreference='Stop'
$source=(Resolve-Path -LiteralPath $PowerPadPath).ProviderPath
$tree=[Management.Automation.Language.Parser]::ParseFile($source,[ref]$null,[ref]$null)
$types=@{}
foreach ($node in $tree.EndBlock.Statements) {
    if ($node -is [Management.Automation.Language.TypeDefinitionAst]) { $types[$node.Name]=$node }
}
$names=[Collections.Generic.List[string]]::new()
$names.Add('PowerPadDocument')
for ($i=0;$i -lt $names.Count;$i++) {
    foreach ($ref in [regex]::Matches($types[$names[$i]].Extent.Text,'\bPowerPad\w+')) {
        if ($types.ContainsKey($ref.Value) -and !$names.Contains($ref.Value)) { $names.Add($ref.Value) }
    }
}
$work=[IO.Directory]::CreateTempSubdirectory('notepad-')
try {
    $dll=Join-Path $work.FullName 'PowerPad.Document.dll'
    & $PscPath -Mode Compile -SourceAst $tree -ClassNames $names.ToArray() -DeclarationsOnly -Deterministic -OutputPath $dll | Out-Null
    $bytes=[IO.File]::ReadAllBytes($dll)
    $image=[Reflection.Assembly]::Load($bytes)
    $image.GetReferencedAssemblies().Name
    $type=$image.GetType('PowerPadDocument',$true)
    $doc=$type::new("first`nlast")
    $doc.BeginGroup()
    $doc.Replace(0,5,'test')
    if ($doc.LineStart(1) -ne 5 -or $doc.GetText(0,4) -ne 'test' -or $doc.Undo() -lt 0 -or $doc.GetText(0,5) -ne 'first') { throw 'Incompatible document' }
    $template=[IO.File]::ReadAllText((Join-Path $PSScriptRoot '../scripts/probes/graphics/Notepad.template.ps1'))
    $license=[IO.File]::ReadAllText((Join-Path (Split-Path $source) 'LICENSE'))
    $header=($license -split "\r?\n" | ForEach-Object { ("# $_").TrimEnd() }) -join "`n"
    $scriptText=$header+"`n"+$template.Replace('@IMAGE@',[Convert]::ToBase64String($bytes))
    [void][scriptblock]::Create($scriptText)
    [IO.File]::WriteAllText($OutputPath,$scriptText)
    "Built $OutputPath with $($names.Count) PowerPad declarations, $($bytes.Length) IL bytes"
}
finally { [IO.File]::Delete($dll);$work.Delete() }
