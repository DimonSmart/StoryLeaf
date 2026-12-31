# Verify the actual packaged app, not an integration-test-only entry point.
# Run only against a fresh Windows CI account with no prior StoryLeaf databases.
param([Parameter(Mandatory)][ValidateSet('normal', 'demo')][string]$Mode)
$ErrorActionPreference = 'Stop'
$release = (Resolve-Path 'build/windows/x64/runner/Release').Path
foreach ($file in @('storyleaf.exe', 'flutter_windows.dll', 'sqlite3.dll', 'sherpa-onnx-c-api.dll', 'onnxruntime.dll', 'data/app.so')) {
    if (!(Test-Path (Join-Path $release $file) -PathType Leaf)) {
        throw "Release bundle is missing $file"
    }
}
$ns = if ($Mode -eq 'demo') { 'storyleaf_demo_v1' } else { 'storyleaf_v1' }
# path_provider uses Windows RoamingAppData and the executable's metadata.
$info = (Get-Item (Join-Path $release 'storyleaf.exe')).VersionInfo
$profileRoot = Join-Path ([Environment]::GetFolderPath('ApplicationData')) $info.CompanyName
$databasePath = Join-Path (Join-Path (Join-Path $profileRoot $info.ProductName) $ns) 'reading.sqlite'
if (Test-Path $databasePath) { throw "Expected a fresh CI profile for $ns" }
$process = Start-Process -FilePath (Join-Path $release 'storyleaf.exe') -WorkingDirectory $release -PassThru
try {
    $deadline = (Get-Date).AddSeconds(45)
    do {
        Start-Sleep -Seconds 1
        $process.Refresh()
        if ($process.HasExited) { throw "StoryLeaf exited early with code $($process.ExitCode)" }
        if ($process.MainWindowHandle -ne 0 -and $process.Responding) {
            $database = Get-Item -LiteralPath $databasePath -ErrorAction SilentlyContinue
            if ($database -and $database.Length -gt 0) {
                Write-Host "Responsive StoryLeaf window with initialized $ns database ($($database.Length) bytes)"
                return
            }
        }
    } while ((Get-Date) -lt $deadline)
    throw "StoryLeaf did not show a responsive window and initialize $ns within 45 seconds."
} finally {
    if (!$process.HasExited) { Stop-Process -Id $process.Id -Force }
}
