' Startet Mouse Bridge for Android ohne sichtbare Konsole.
strDir = CreateObject("Scripting.FileSystemObject").GetParentFolderName(WScript.ScriptFullName)
strCommand = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File """ & strDir & "\MouseBridgeForAndroid.ps1"""
CreateObject("Wscript.Shell").Run strCommand, 0, False