# Launch smoke test for a packaged ArcX build, run in CI on a real Windows runner.
# Extracts the ZIP into a clean folder, seeds a session with one tab (example.com),
# launches ArcX.exe and checks that it stays up, opens a window, starts WebView2 and
# loads the page (it must show up in history.json).
param(
    [Parameter(Mandatory)] [string] $Zip,
    [Parameter(Mandatory)] [string] $Arch,
    [string] $ScreenshotPath = "smoke-$Arch.png",
    [int] $WaitSeconds = 90
)
$ErrorActionPreference = 'Stop'

$clean = Join-Path $env:RUNNER_TEMP "arcx-smoke-$Arch"
if (Test-Path $clean) { Remove-Item $clean -Recurse -Force }
Expand-Archive -Path $Zip -DestinationPath $clean
$exe = Join-Path $clean "ArcX-Windows-$Arch\ArcX.exe"
if (-not (Test-Path $exe)) { throw "ArcX.exe not found at $exe" }
Write-Host "Extracted to $clean; files: $((Get-ChildItem $clean -Recurse -File).Count)"

# Fresh data folder with one Today tab, so startup creates a WebView2 and navigates.
$data = Join-Path $env:LOCALAPPDATA 'ArcX'
if (Test-Path $data) { Remove-Item $data -Recurse -Force }
New-Item -ItemType Directory -Path $data | Out-Null
$spaceId = [guid]::NewGuid(); $tabId = [guid]::NewGuid()
$now = (Get-Date).ToString('o')
$session = @"
{
  "version": 1,
  "spaces": [ { "id": "$spaceId", "name": "Personal", "colorHex": "#7C5CFF", "icon": "person",
    "profileName": "space-smoketest", "pinned": [],
    "tabs": [ { "id": "$tabId", "url": "https://example.com/", "title": "Example", "lastActive": "$now" } ],
    "collapsedFolders": [], "selectedTabId": "$tabId" } ],
  "selectedSpaceId": "$spaceId", "favorites": [], "sidebarVisible": true, "sidebarWidth": 264
}
"@
Set-Content -Path (Join-Path $data 'session.json') -Value $session -Encoding UTF8

# Distinguish "the runner has no network" from "ArcX didn't load the page".
try {
    $probe = Invoke-WebRequest -Uri 'https://example.com/' -UseBasicParsing -TimeoutSec 20
    Write-Host "Network check: example.com answered HTTP $($probe.StatusCode)"
} catch { Write-Host "Network check: example.com unreachable from this runner ($($_.Exception.Message))" }

$started = Get-Date
$process = Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe) -PassThru
$deadline = (Get-Date).AddSeconds($WaitSeconds)
$historyFile = Join-Path $data 'history.json'
$loaded = $false
while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 3
    if ($process.HasExited) { break }
    if ((Test-Path $historyFile) -and ((Get-Content $historyFile -Raw) -match 'example\.com')) { $loaded = $true; break }
}

$failures = @()
if ($process.HasExited) {
    $failures += "ArcX.exe exited early with code $($process.ExitCode)"
} else {
    $process.Refresh()
    Write-Host "Process alive: PID $($process.Id), window '$($process.MainWindowTitle)', handle $($process.MainWindowHandle)"
    if ($process.MainWindowHandle -eq 0) { $failures += 'No main window handle' }
}
$webviewFolder = Join-Path $data 'WebView2\EBWebView'
if (Test-Path $webviewFolder) { Write-Host 'WebView2 user data folder created' } else { $failures += 'WebView2 did not start (no EBWebView folder)' }
if ($loaded) {
    Write-Host "Page loaded: example.com recorded in history.json after $([int]((Get-Date) - $started).TotalSeconds) s"
} else {
    $failures += "example.com was not loaded within $WaitSeconds s (not in history.json)"
    Write-Host '--- diagnostics ---'
    Get-ChildItem $data -Recurse -Depth 1 | Select-Object -First 40 | ForEach-Object { Write-Host "  $($_.FullName.Substring($data.Length))" }
    if (Test-Path $historyFile) { Write-Host "history.json: $(Get-Content $historyFile -Raw)" } else { Write-Host 'history.json: not written' }
}
$errorLog = Join-Path $data 'errors.log'
if (Test-Path $errorLog) { Write-Host '--- errors.log ---'; Get-Content $errorLog; $failures += 'errors.log was written' }

# Screenshot of the desktop as evidence (best effort).
try {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bitmap = New-Object System.Drawing.Bitmap $bounds.Width, $bounds.Height
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $graphics.CopyFromScreen($bounds.Location, [System.Drawing.Point]::Empty, $bounds.Size)
    $bitmap.Save($ScreenshotPath, [System.Drawing.Imaging.ImageFormat]::Png)
    Write-Host "Screenshot saved to $ScreenshotPath"
} catch { Write-Host "Screenshot failed: $_" }

if (-not $process.HasExited) {
    $null = $process.CloseMainWindow()
    if (-not $process.WaitForExit(10000)) { Stop-Process -Id $process.Id -Force }
    Write-Host 'ArcX closed'
}
if (Test-Path (Join-Path $data 'session.json')) { Write-Host 'session.json present after close' }

if ($failures.Count -gt 0) { $failures | ForEach-Object { Write-Host "FAIL: $_" }; exit 1 }
Write-Host "SMOKE TEST PASSED ($Arch)"
