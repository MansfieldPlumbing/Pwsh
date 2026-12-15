# Exercise the value and writeback of the expression used to allocate tab IDs.
# Run the same declarations under SMA and the compiled CoreLib-only image.
#requires -Version 7.7
param([Parameter(Mandatory)][string] $PscPath)
$ErrorActionPreference = 'Stop'
class TabCounter {
    [int] $Next = 1
    [int] $Assigned
    [int] $Calls
    [int[]] $Slots = @(9,18)
    [Nullable[int]] $Optional
    [TabCounter] Owner() { $this.Calls += 1; return $this }
    [int] OwnerStep() { $this.Assigned = $this.Owner().Next++; return $this.Assigned }
    [int] NegativeIndex() { $this.Assigned = --$this.Slots[-1]; return $this.Assigned }
    [Nullable[int]] OptionalStep() { return $this.Optional++ }
    [int] Index() { $this.Calls += 1; return 0 }
    [int] Allocate() { $this.Assigned = $this.Next++; return $this.Assigned }
    [int] Release() { $this.Assigned = $this.Next--; return $this.Assigned }
    [int] Advance() { $this.Assigned = ++$this.Next; return $this.Assigned }
    [int] Retreat() { $this.Assigned = --$this.Next; return $this.Assigned }
    [int] Indexed() { $this.Assigned = $this.Slots[$this.Index()]++; return $this.Assigned }
    [int] Local() {
        [int]$value = 17
        [int]$original = $value--
        return $original * 100 + $value
    }
}
function Measure-Counter([type] $Type) {
    $counter = $Type::new()
    $counter.Allocate()
    $counter.Next
    $counter.Release()
    $counter.Next
    $counter.Advance()
    $counter.Next
    $counter.Retreat()
    $counter.Next
    $counter.Indexed()
    $counter.Slots[0]
    $counter.Calls
    $counter.Local()
    $counter.OwnerStep()
    $counter.Next
    $counter.Calls
    $counter.NegativeIndex()
    $counter.Slots[1]
    $counter.OptionalStep()
    $counter.Optional
    $counter.OptionalStep()
    $counter.Optional
}
$expected = (Measure-Counter ([TabCounter])) -join ','
if ($expected -cne '1,2,2,1,2,2,1,1,9,10,1,1716,1,2,2,17,17,0,1,1,2') { throw "Unexpected PowerShell reference $expected" }
$directory = [IO.Directory]::CreateTempSubdirectory('pwsh-step-')
try {
    $path = Join-Path $directory.FullName 'Counter.dll'
    $null = & $PscPath -Mode Compile -SourcePath $PSCommandPath -DeclarationsOnly -ClassNames TabCounter -OutputPath $path -Deterministic
    $bytes = [IO.File]::ReadAllBytes($path)
    $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
    [IO.File]::Delete($path)
    $null = & $PscPath -Mode Compile -SourcePath $PSCommandPath -DeclarationsOnly -ClassNames TabCounter -OutputPath $path -Deterministic
    if ((Get-FileHash -LiteralPath $path).Hash -cne $hash) { throw 'Unary fixture emitted different IL on the second build.' }
    $assembly = [Reflection.Assembly]::Load($bytes)
    if (@($assembly.GetReferencedAssemblies() | Where-Object Name -cne 'System.Private.CoreLib').Count) {
        throw 'The compiled counter gained an external dependency.'
    }
    $actual = (Measure-Counter ($assembly.GetType('TabCounter',$true))) -join ','
    if ($actual -cne $expected) { throw "Expected $expected, compiled $actual" }
    "PASS prefix, postfix, writeback, single evaluation and deterministic IL $hash"
}
finally { $directory.Delete($true) }
