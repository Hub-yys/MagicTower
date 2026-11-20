# ---------------------------------------------------------------------------
#  Close the Godot instances that are running THIS project, and only those.
#
#  Called from build.bat, but only after a link attempt failed with
#  "cannot open output file ... Permission denied" -- which means a running
#  Godot is holding bin\magictower_core.*.dll.
#
#  Why not plain `taskkill /IM Godot_..._win64.exe /F`:
#    The first version of build.bat did exactly that, on every build. Pressing
#    Run in CLion triggers Build Before Run -> build.bat -> the game window
#    that was already open was killed instantly, with no message anywhere
#    (taskkill /F writes no log, no crash report). It looked like a random
#    crash. Killing by image name also takes down games from other projects.
#
#  Command lines look like:
#    "D:\Godot 4.7\Godot_v4.7.2-stable_win64.exe" --path "D:/AI WorkSpace/.../MagicTower"
#  Note the --path uses forward slashes while %CD% uses backslashes, so both
#  spellings have to be matched.
#
#  Keep this file ASCII-only: Windows PowerShell 5.1 reads .ps1 as ANSI when
#  there is no BOM, which would mangle non-ASCII text.
# ---------------------------------------------------------------------------

param(
    [Parameter(Mandatory = $true)][string]$ProjectDir
)

$root = $ProjectDir.TrimEnd('\', '/')
if ([string]::IsNullOrWhiteSpace($root)) {
    Write-Host "[build] kill_project_godot: empty project dir, nothing to do"
    exit 0
}
$rootFwd = $root -replace '\\', '/'

$names = @(
    'Godot_v4.7.2-stable_win64.exe',
    'Godot_v4.7.2-stable_win64_console.exe'
)

$killed = 0
foreach ($n in $names) {
    $procs = Get-CimInstance Win32_Process -Filter "Name='$n'" -ErrorAction SilentlyContinue
    foreach ($p in @($procs)) {
        if ($null -eq $p) { continue }
        $cmd = $p.CommandLine
        if ([string]::IsNullOrEmpty($cmd)) { continue }
        if ($cmd.Contains($root) -or $cmd.Contains($rootFwd)) {
            Write-Host ("[build] closing Godot PID " + $p.ProcessId + " (holds this project's DLL)")
            Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
            $killed++
        }
    }
}

if ($killed -eq 0) {
    Write-Host "[build] no Godot instance for this project is running"
} else {
    Write-Host ("[build] closed " + $killed + " Godot instance(s)")
}
exit 0
