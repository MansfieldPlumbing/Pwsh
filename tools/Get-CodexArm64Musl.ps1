#requires -Version 7.7

[CmdletBinding()]
param(
    [string] $OutputDirectory = (Join-Path $PSScriptRoot '../build/codex-arm64-musl'),
    [string] $ArchivePath
)

$ErrorActionPreference = 'Stop'
$release = 'rust-v0.177.4'
$member = 'codex-aarch64-unknown-linux-musl'
$archiveLength = 121832776L
$archiveDigest = '191243322A421A9D6004051ABAE7258438566B726AC748D91A10C6AAF01BFEFF'
$executableLength = 296758304L
$executableDigest = '8258EB0E4EBC1E36AFD199F9F043B3B7C81FD3BBD164F497838D5A3C0566C8A5'
$directory = [IO.Directory]::CreateDirectory($OutputDirectory).FullName
$executablePath = Join-Path $directory 'codex'

function Assert-CodexFile([string] $Path, [long] $ExpectedLength, [string] $ExpectedDigest) {
    if ([IO.FileInfo]::new($Path).Length -ne $ExpectedLength -or
        (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -cne $ExpectedDigest) {
        throw "The file at '$Path' does not match the pinned Codex $release input."
    }
}

if ([IO.File]::Exists($executablePath)) {
    Assert-CodexFile $executablePath $executableLength $executableDigest
}
else {
    $archiveTemp = $executableTemp = $null
    try {
        if ($ArchivePath) {
            $archive = (Resolve-Path -LiteralPath $ArchivePath).ProviderPath
        }
        else {
            $archiveTemp = Join-Path $directory ("codex-" + [Guid]::NewGuid() + '.tar.gz.download')
            $uri = "https://github.com/openai/codex/releases/download/$release/$member.tar.gz"
            Invoke-WebRequest -Uri $uri -OutFile $archiveTemp
            $archive = $archiveTemp
        }
        Assert-CodexFile $archive $archiveLength $archiveDigest

        $executableTemp = Join-Path $directory ("codex-" + [Guid]::NewGuid() + '.download')
        $source = [IO.File]::OpenRead($archive)
        try {
            $gzip = [IO.Compression.GZipStream]::new($source, [IO.Compression.CompressionMode]::Decompress)
            try {
                $tar = [System.Formats.Tar.TarReader]::new($gzip, $true)
                try {
                    $entry = $tar.GetNextEntry()
                    if ($null -eq $entry -or $entry.Name -cne $member -or
                        $entry.EntryType -notin 'RegularFile', 'V7RegularFile' -or $entry.Length -ne $executableLength) {
                        throw 'The pinned archive did not contain the expected regular Codex executable.'
                    }
                    $destination = [IO.File]::Open($executableTemp, [IO.FileMode]::CreateNew)
                    try { $entry.DataStream.CopyTo($destination) }
                    finally { $destination.Dispose() }
                    if ($null -ne $tar.GetNextEntry()) { throw 'The Codex archive contains an unexpected extra entry.' }
                }
                finally { $tar.Dispose() }
            }
            finally { $gzip.Dispose() }
        }
        finally { $source.Dispose() }
        Assert-CodexFile $executableTemp $executableLength $executableDigest
        [IO.File]::Move($executableTemp, $executablePath)
    }
    finally {
        if ($archiveTemp) { [IO.File]::Delete($archiveTemp) }
        if ($executableTemp) { [IO.File]::Delete($executableTemp) }
    }
}

[pscustomobject]@{
    Release = $release
    Path = $executablePath
    Sha256 = $executableDigest
}
