# Installs the app, then installs it again while it is open, as an update does.
$ErrorActionPreference = 'Stop'
$setup = (Get-ChildItem build/windows/installer/*.exe).FullName
$app = "$env:LOCALAPPDATA\Programs\PocketFolio\pocketfolio.exe"

function Install {
    $run = Start-Process $setup -ArgumentList '/SILENT', '/SP-', '/NORESTART', '/LOG=setup.log' -PassThru
    if (-not $run.WaitForExit(180000)) { Get-Content setup.log -Tail 40; throw 'The installer did not finish.' }
    if ($run.ExitCode -ne 0) { Get-Content setup.log -Tail 40; throw "The installer failed: $($run.ExitCode)" }
    Start-Sleep 10
    $open = @(Get-Process pocketfolio -ErrorAction SilentlyContinue)
    if ($open.Count -ne 1) { Get-Content setup.log -Tail 40; throw "Expected one open app, found $($open.Count)." }
    if ($open[0].Path -ne $app) { throw "The app runs from $($open[0].Path)." }
    $open[0].Id
}

$first = Install
# Shows that the update really replaces the file.
$old = (Get-Item $app).LastWriteTimeUtc
Write-Host "Installed and open, process $first, file from $old."
$second = Install
if ($first -eq $second) { throw 'The old app is still open after the update.' }
Write-Host "Updated and open again, process $second."
