# A session report that also leaves the app folder available at the prompt.
$Apps = [IO.Path]::Combine($env:PWSH_USER_SCRIPTS, 'Apps')
[void][IO.Directory]::CreateDirectory($Apps)
'Workspace'
"PowerShell   $($PSVersionTable.PSVersion)"
"Runtime      $([Runtime.InteropServices.RuntimeInformation]::FrameworkDescription)"
"Process      $([Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture)"
"Processors   $([Environment]::ProcessorCount)"
"Working set  $([Math]::Round([Environment]::WorkingSet / 1MB)) MiB"
''
'Your app folder is available as $Apps'
$Apps
'Save a .ps1 file here, then open the tab menu.'
