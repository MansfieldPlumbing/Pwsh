# Profile IDs are stable directory names, never executable command lines.
# The settings file contains preferences only. New named shells are opt-in.
function Get-WorkspaceProfiles([string]$Root,[string]$Legacy,[string[]]$Tools) {
    $dir=[IO.Directory]::CreateDirectory([IO.Path]::Combine($Root,'Profiles'))
    if ($dir.LinkTarget) { throw 'Linked profile directory' }
    $shells=[ordered]@{}
    $shells['PowerShell']=@{Name='PowerShell';Path=$Legacy}
    foreach ($folder in $dir.EnumerateDirectories()) {
        if ($folder.LinkTarget -or $folder.Name -notmatch '^[\p{L}\p{N}_-][\p{L}\p{N} _-]{0,39}$' -or $folder.Name -eq 'Defaults') {continue}
        $path=[IO.Path]::Combine($folder.FullName,'Profile.ps1')
        if ([IO.FileInfo]::new($path).LinkTarget) {continue}
        $shells[$folder.Name]=@{Name=$folder.Name;Path=$path}
    }
    foreach ($tool in $Tools) {
        if ($tool) { $shells["pty/$tool"]=@{Name=$tool;Tool=$tool} }
    }
    $state=@{Shells=$shells;Default='PowerShell';Edit='Defaults';Overrides=@{};Root=$dir.FullName
        Path=[IO.Path]::Combine($dir.FullName,'appearance.txt');Schemes=[ordered]@{};Syntax=[ordered]@{}}
    # PowerPadColorScheme.TerminalDefaults: foreground, background, cursor,
    # selection, then 16 ANSI colors. Keep the donor order.
    $tables=@(
        'Dimidium|#BAB7B6|#141414|#37E57B|#8DB8E5|#000000|#CF494C|#60B442|#DB9C11|#0575D8|#AF5ED2|#1DB6BB|#BAB7B6|#817E7E|#FF643B|#37E57B|#FCCD1A|#688DFD|#ED6FE9|#32E0FB|#DEE3E4'
        'Ottosson|#bebebe|#000000|#ffffff|#92a4fd|#000000|#be2c21|#3fae3a|#be9a4a|#204dbe|#bb54be|#00a7b2|#bebebe|#808080|#ff3e30|#58ea51|#ffc944|#2f6aff|#fc74ff|#00e1f0|#ffffff'
        'Campbell|#CCCCCC|#0C0C0C|#FFFFFF|#FFFFFF|#0C0C0C|#C50F1F|#13A10E|#C19C00|#0037DA|#881798|#3A96DD|#CCCCCC|#767676|#E74856|#16C60C|#F9F1A5|#3B78FF|#B4009E|#61D6D6|#F2F2F2'
        'Campbell Powershell|#CCCCCC|#012456|#FFFFFF|#FFFFFF|#0C0C0C|#C50F1F|#13A10E|#C19C00|#0037DA|#881798|#3A96DD|#CCCCCC|#767676|#E74856|#16C60C|#F9F1A5|#3B78FF|#B4009E|#61D6D6|#F2F2F2'
        'Vintage|#C0C0C0|#000000|#FFFFFF|#FFFFFF|#000000|#800000|#008000|#808000|#000080|#800080|#008080|#C0C0C0|#808080|#FF0000|#00FF00|#FFFF00|#0000FF|#FF00FF|#00FFFF|#FFFFFF'
        'One Half Dark|#DCDFE4|#282C34|#FFFFFF|#FFFFFF|#282C34|#E06C75|#98C379|#E5C07B|#61AFEF|#C678DD|#56B6C2|#DCDFE4|#5A6374|#E06C75|#98C379|#E5C07B|#61AFEF|#C678DD|#56B6C2|#DCDFE4'
        'One Half Light|#383A42|#FAFAFA|#4F525D|#383A42|#383A42|#E45649|#50A14F|#C18301|#0184BC|#A626A4|#0997B3|#FAFAFA|#4F525D|#DF6C75|#98C379|#E4C07A|#61AFEF|#C577DD|#56B5C1|#FFFFFF'
        'Solarized Dark|#839496|#002B36|#FFFFFF|#FFFFFF|#002B36|#DC322F|#859900|#B58900|#268BD2|#D33682|#2AA198|#EEE8D5|#073642|#CB4B16|#586E75|#657B83|#839496|#6C71C4|#93A1A1|#FDF6E3'
        'Solarized Light|#657B83|#FDF6E3|#002B36|#2C4D57|#002B36|#DC322F|#859900|#B58900|#268BD2|#D33682|#2AA198|#EEE8D5|#073642|#CB4B16|#586E75|#657B83|#839496|#6C71C4|#93A1A1|#FDF6E3'
        'Tango Dark|#D3D7CF|#000000|#FFFFFF|#FFFFFF|#000000|#CC0000|#4E9A06|#C4A000|#3465A4|#75507B|#06989A|#D3D7CF|#555753|#EF2929|#8AE234|#FCE94F|#729FCF|#AD7FA8|#34E2E2|#EEEEEC'
        'Tango Light|#555753|#FFFFFF|#000000|#141414|#000000|#CC0000|#4E9A06|#C4A000|#3465A4|#75507B|#06989A|#D3D7CF|#555753|#EF2929|#8AE234|#FCE94F|#729FCF|#AD7FA8|#34E2E2|#EEEEEC'
        'Dark+|#cccccc|#1e1e1e|#808080|#ffffff|#000000|#cd3131|#0dbc79|#e5e510|#2472c8|#bc3fbc|#11a8cd|#e5e5e5|#666666|#f14c4c|#23d18b|#f5f543|#3b8eea|#d670d6|#29b8db|#e5e5e5'
        'VSCode Dark Modern|#CCCCCC|#1F1F1F|#FFFFFF|#264F78|#000000|#CD3131|#0DBC79|#E5E510|#2472C8|#BC3FBC|#11A8CD|#E5E5E5|#666666|#F14C4C|#23D18B|#F5F543|#3B8EEA|#D670D6|#29B8DB|#E5E5E5'
        'VSCode Light Modern|#3B3B3B|#FFFFFF|#000000|#ADD6FF|#000000|#CD3131|#00BC00|#949800|#0451A5|#BC05BC|#0598BC|#555555|#666666|#CD3131|#14CE14|#B5BA00|#0451A5|#BC05BC|#0598BC|#A5A5A5'
        'CGA|#AAAAAA|#000000|#00AA00|#FFFFFF|#000000|#AA0000|#00AA00|#AA5500|#0000AA|#AA00AA|#00AAAA|#AAAAAA|#555555|#FF5555|#55FF55|#FFFF55|#5555FF|#FF55FF|#55FFFF|#FFFFFF'
        'IBM 5153|#AAAAAA|#000000|#00AA00|#FFFFFF|#000000|#AA0000|#00AA00|#C47E00|#0000AA|#AA00AA|#00AAAA|#AAAAAA|#555555|#FF5555|#55FF55|#FFFF55|#5555FF|#FF55FF|#55FFFF|#FFFFFF'
    )
    foreach ($line in $tables) {
        $parts=$line.Split('|')
        $state.Schemes[$parts[0]]=[int[]]@(foreach ($rgb in $parts[1..20]) { [Convert]::ToInt32($rgb.Substring(1),16) })
    }
    # PowerPadSettings.ResolveSyntax, in PowerPadSyntaxColors index order.
    $state.Syntax['PowerPad Dark']=@(0x9da8ba,0xff8994,0xa5db9f,0xf0ce8b,0x9dbbff,0xd5a8f0,0x98dee7)
    $state.Syntax['PowerPad Light']=@(0x626b79,0xb42943,0x28652a,0x745208,0x2959a5,0x803277,0x246970)
    $state.Syntax['Visual Studio Dark+']=@(0x6a9955,0x569cd6,0xce9178,0xb5cea8,0x9cdcfe,0xc586c0,0x4ec9b0)
    $state.Syntax['Visual Studio Light+']=@(0x008000,0x0000ff,0xa31515,0x098658,0x001080,0xaf00db,0x267f99)
    if ([IO.File]::Exists($state.Path)) {
        foreach ($line in [IO.File]::ReadAllLines($state.Path)) {
            $id,$key,$val=$line.Split('|')
            if ($key -eq 'Default' -and $shells.Contains($val)) { $state.Default=$val;continue }
            if ($id -ne 'Defaults' -and !$shells.Contains($id)) {continue}
            if (($key -eq 'Schemes' -and $state.Schemes.Contains($val)) -or
                ($key -eq 'Syntax' -and $state.Syntax.Contains($val))) { $state.Overrides["$id|$key"]=$val }
        }
    }
    return $state
}

function Get-ProfileChoice($State,$Id,$Key) {
    $value=$State.Overrides["$Id|$Key"]
    if (!$value) { $value=$State.Overrides["Defaults|$Key"] }
    if ($value) { return $value }
    if ($Key -eq 'Syntax') { return 'Visual Studio Dark+' }
    return 'Campbell'
}

function Set-ProfileChoice($State,$Key,$Value) {
    $id=$State.Edit
    if ($Key -eq 'Edit') {
        if ($Value -ne 'Defaults' -and !$State.Shells.Contains($Value)) {throw 'Unknown profile'}
        $State.Edit=$Value
        return
    }
    $next=$State.Overrides.Clone()
    $default=$State.Default
    if ($Key -eq 'Default' -and $State.Shells.Contains($Value)) { $default=$Value }
    elseif ($Key -in 'Syntax','Schemes') {
        if ($Value -eq 'Inherit') { $next.Remove("$id|$Key") }
        elseif ($State[$Key].Contains($Value)) { $next["$id|$Key"]=$Value }
        else { throw 'Unknown scheme' }
    }
    else { throw 'Unknown profile choice' }
    $lines=@("Workspace|Default|$default") + @(foreach ($pair in $next.GetEnumerator()) { "$($pair.Key)|$($pair.Value)" })
    $temp=$State.Path+'.'+[guid]::NewGuid().ToString('N')
    [IO.File]::WriteAllLines($temp,[string[]]$lines)
    [IO.File]::Move($temp,$State.Path,$true)
    $State.Default=$default
    $State.Overrides=$next
}
Export-ModuleMember -Function Get-WorkspaceProfiles,Get-ProfileChoice,Set-ProfileChoice
