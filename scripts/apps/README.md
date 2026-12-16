# Workspace apps

Build the three apps in a fresh directory with PowerShell 7.7 from the repository root.

```powershell
./tools/New-WorkspaceApps.ps1 -PscPath ../psc/PSC.ps1 -PowerPadPath ../codepad/PowerPad.ps1 -OutputDirectory ./build/Apps
```

Copy each generated script into the test app's `$env:PWSH_USER_SCRIPTS/Apps` directory. Open it from the dropdown in the tab strip. Files here are opt-in samples, separate from startup assets.

- The generated Notepad.canvas.ps1 includes the PSC-compiled PowerPad document and lexer assembly. See tools/New-NotepadApp.ps1 for the source inputs and tools/Test-NotepadApp.ps1 for checks.
- CanvasDemo.canvas.ps1 comes from scripts/CellCanvas.ps1 and scripts/probes/graphics/CanvasDemo.template.ps1 via tools/Test-GraphicsCanvas.ps1 -OutputPath. Choose a new output file.
- [Clipping](../probes/graphics/Clipping.canvas.ps1) is already standalone.
- [Cube](../graphics/Cube.ps1) is a PixelApp. Pass its source to setup.ps1 with -PixelAppPath at build time.

Edit the templates and regenerate the scripts when changing an adapter. Only open scripts you trust. They run in the host process.
