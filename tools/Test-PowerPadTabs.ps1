# Compare against the actual PowerPadModel without starting its application.
#requires -Version 7.7
param([Parameter(Mandatory)][string] $PowerPadPath,[Parameter(Mandatory)][string] $PscPath)
$ErrorActionPreference='Stop'
$pad=[Reflection.Assembly]::LoadFrom((Resolve-Path $PowerPadPath).ProviderPath)
$modelType=$pad.GetType('PowerPadModel',$true)
$prefsType=$pad.GetType('PowerPadSettings',$true)
$api=& $PscPath -Mode Api
$doc=$api.OpenDocument((Resolve-Path "$PSScriptRoot/../modules/Workspace.psm1").ProviderPath)
$scope=$doc.Query('Declaration','TabStrip','',256)[0].Target.Parent.Parent
$image=$api.LowerDeclarations($scope,[string[]]@('WorkspaceTab','SettingCard','SettingsTab','TabStrip','ConsoleTabs'))
$stripType=$image.GetType('ConsoleTabs',$true)
$tabType=$image.GetType('WorkspaceTab',$true)
function Compare-Strip($stage) {
    $expected=$model.State().Tabs
    if (($expected.Id -join ',') -ne ($strip.Items.Id -join ',') -or $model.Active().Id -ne $strip.Active.Id) {
        throw "PowerPad mismatch at $stage, source $source gap $gap"
    }
}
$count=0
foreach ($size in 2..8) {
    foreach ($source in 1..$size) {
        foreach ($gap in 0..$size) {
            $model=$modelType::new($prefsType::new())
            $strip=$stripType::new()
            for ($i=1;$i -le $size;$i++) {
                $null=$model.NewTab()
                $strip.Add($tabType::new())
            }
            $model.MoveTab($source,$gap)
            if (!$strip.MoveTab($source,$gap)) { throw 'Rejected valid move' }
            Compare-Strip 'move'
            $model.CloseTab($source)
            if (!$strip.Close()) { throw 'Rejected idle close' }
            Compare-Strip 'close'
            $count++
        }
    }
}
"PASS $count move/close sequences with matching PowerPad and PSC tab order and active ID"
