Set WshShell = CreateObject("WScript.Shell")
WshShell.CurrentDirectory = "D:\GitHub Project\MagicTower"
WshShell.Run """D:\Godot\Godot_v4.7.2-stable_win64.exe"" --path ""D:\GitHub Project\MagicTower""", 1, False
