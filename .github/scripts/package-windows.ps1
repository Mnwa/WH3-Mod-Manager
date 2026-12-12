param([string]$Tag = '')
$ErrorActionPreference = 'Stop'

$package = 'dist/package'
$assets = 'dist/assets'
# A fresh output directory prevents stale files from entering a rerun's release.
if (Test-Path 'dist') { Remove-Item 'dist' -Recurse -Force }
New-Item -ItemType Directory -Path $package,$assets -Force | Out-Null
$exe = 'target/x86_64-pc-windows-msvc/release/wh3-mod-manager.exe'
# Windows resolves every import before `main`; 0.3.6 shipped without its Common Controls
# v6 manifest and never started. The Steam worker answers an empty request with an error
# and exits with 0 without Steam or a window, so it proves that the executable loads.
$start = [Diagnostics.ProcessStartInfo]::new((Resolve-Path $exe).Path, '--steam-worker')
$start.UseShellExecute = $false
$start.RedirectStandardInput = $true
$start.RedirectStandardOutput = $true
$process = [Diagnostics.Process]::Start($start)
$process.StandardInput.Close()
# A loader error may wait behind a system dialog instead of exiting.
if (-not $process.WaitForExit(60000)) {
    $process.Kill()
    throw 'The executable did not start: no answer within 60 seconds.'
}
if ($process.ExitCode -ne 0) {
    throw ('The executable did not start: exit code 0x{0:X8}.' -f $process.ExitCode)
}
Copy-Item $exe "$package/"
# Steam Workshop features run in a worker that loads steam_api64.dll from the
# executable's folder; ship the redistributable that steamworks-sys linked against.
# Cargo's build-dir layout moved build-script output from `build/<pkg>-<hash>/out` to
# `build/<pkg>/<hash>/out`; accept both so the script works with any stable toolchain.
$buildDir = 'target/x86_64-pc-windows-msvc/release/build'
$steamApi = Get-ChildItem "$buildDir/steamworks-sys-*/out/steam_api64.dll",
        "$buildDir/steamworks-sys/*/out/steam_api64.dll" -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $steamApi) { throw 'steam_api64.dll was not produced by the build.' }
Copy-Item $steamApi.FullName "$package/"
Copy-Item LICENSE,README.md "$package/"
Copy-Item docs -Destination "$package/docs" -Recurse

Get-ChildItem "$package/*.exe","$package/*.dll" | Sort-Object Name | ForEach-Object {
    $hash = Get-FileHash $_.FullName -Algorithm SHA256
    "$($hash.Hash.ToLower())  $($_.Name)"
} | Set-Content "$package/SHA256SUMS.txt" -Encoding utf8

$archive = if ($Tag) { "WH3-Mod-Manager-$Tag-windows-x64.zip" } else { 'WH3-Mod-Manager-windows-x64.zip' }
Compress-Archive -Path "$package/*" -DestinationPath "$assets/$archive"
Copy-Item "$package/*.dll" "$assets/"
# The self-updater requires an asset name different from the installed executable's
# (see EXE_ASSET in crates/core/src/update.rs).
Copy-Item "$package/wh3-mod-manager.exe" "$assets/wh3-mod-manager-windows-x64.exe"
Get-ChildItem "$assets/*" -File -Exclude 'SHA256SUMS.txt' | Sort-Object Name | ForEach-Object {
    $hash = Get-FileHash $_.FullName -Algorithm SHA256
    "$($hash.Hash.ToLower())  $($_.Name)"
} | Set-Content "$assets/SHA256SUMS.txt" -Encoding utf8
