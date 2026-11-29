$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$toolsDirectory = Join-Path $projectRoot "tools"
$runtimeDirectory = Join-Path $toolsDirectory "ffmpeg"
$stagingDirectory = Join-Path $toolsDirectory ".ffmpeg-build"
$archivePath = Join-Path $stagingDirectory "ffmpeg.zip"
$checksumPath = Join-Path $stagingDirectory "ffmpeg.zip.sha256"
$unpackDirectory = Join-Path $stagingDirectory "unpacked"
$archiveUrl = "https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip"

if ((Test-Path -LiteralPath (Join-Path $runtimeDirectory "bin\ffmpeg.exe")) -and
    (Test-Path -LiteralPath (Join-Path $runtimeDirectory "bin\ffprobe.exe"))) {
    $existingFilters = & (Join-Path $runtimeDirectory "bin\ffmpeg.exe") -hide_banner -filters 2>&1 | Out-String
    if ($LASTEXITCODE -eq 0 -and $existingFilters -match "\bgfxcapture\b") {
        Remove-Item -LiteralPath (Join-Path $runtimeDirectory "bin\ffplay.exe") -Force -ErrorAction SilentlyContinue
        Write-Output "A verified FFmpeg runtime is already prepared for packaging."
        exit 0
    }
}

New-Item -ItemType Directory -Path $stagingDirectory -Force | Out-Null
try {
    Write-Output "Downloading the FFmpeg runtime for the Windows installer..."
    $finalArchiveUrl = (& curl.exe --location --fail --silent --show-error --proto "=https" --proto-redir "=https" --output $archivePath --write-out "%{url_effective}" $archiveUrl | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) { throw "FFmpeg could not be downloaded (curl exit code $LASTEXITCODE)." }
    if (-not $finalArchiveUrl.StartsWith("https://", [StringComparison]::OrdinalIgnoreCase) -or
        ([Uri]$finalArchiveUrl).Host -notin @("www.gyan.dev", "gyan.dev")) {
        throw "The FFmpeg archive redirected to an untrusted host."
    }

    & curl.exe --location --fail --silent --show-error --proto "=https" --proto-redir "=https" --output $checksumPath "$finalArchiveUrl.sha256"
    if ($LASTEXITCODE -ne 0) { throw "The FFmpeg checksum could not be downloaded." }
    $checksumMatch = [Regex]::Match((Get-Content -LiteralPath $checksumPath -Raw).Trim(), "^([a-fA-F0-9]{64})(?:\s|$)")
    if (-not $checksumMatch.Success) { throw "The FFmpeg server did not provide a valid SHA-256 checksum." }
    $expectedHash = $checksumMatch.Groups[1].Value.ToLowerInvariant()
    $sha256 = [Security.Cryptography.SHA256]::Create()
    $archiveStream = [IO.File]::OpenRead($archivePath)
    try { $actualHash = [BitConverter]::ToString($sha256.ComputeHash($archiveStream)).Replace("-", "").ToLowerInvariant() }
    finally { $archiveStream.Dispose(); $sha256.Dispose() }
    if ($actualHash -ne $expectedHash) { throw "FFmpeg SHA-256 verification failed." }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($archivePath, $unpackDirectory)
    $ffmpegPath = Get-ChildItem -LiteralPath $unpackDirectory -Filter "ffmpeg.exe" -File -Recurse | Select-Object -First 1
    if (-not $ffmpegPath) { throw "The FFmpeg archive does not contain ffmpeg.exe." }
    $binDirectory = $ffmpegPath.Directory.FullName
    foreach ($requiredFile in @("ffprobe.exe")) {
        if (-not (Test-Path -LiteralPath (Join-Path $binDirectory $requiredFile))) {
            throw "The FFmpeg archive is missing $requiredFile."
        }
    }

    $filters = & $ffmpegPath.FullName -hide_banner -filters 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0 -or $filters -notmatch "\bgfxcapture\b") {
        throw "The FFmpeg build is missing the Windows Graphics Capture filter required by Clipfarm."
    }
    $encoders = & $ffmpegPath.FullName -hide_banner -encoders 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0 -or $encoders -notmatch "\baac\b" -or $encoders -notmatch "\blibx264\b") {
        throw "The FFmpeg build is missing the audio or CPU fallback encoders required by Clipfarm."
    }

    $resolvedTools = (Resolve-Path -LiteralPath $toolsDirectory).Path
    $resolvedRuntimeParent = [IO.Path]::GetFullPath((Split-Path -Parent $runtimeDirectory))
    if (-not $resolvedRuntimeParent.Equals($resolvedTools, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to replace FFmpeg outside the project tools directory."
    }
    if (Test-Path -LiteralPath $runtimeDirectory) {
        Remove-Item -LiteralPath $runtimeDirectory -Recurse -Force
    }
    New-Item -ItemType Directory -Path $runtimeDirectory -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $runtimeDirectory "bin") -Force | Out-Null
    Copy-Item -Path (Join-Path $binDirectory "*") -Destination (Join-Path $runtimeDirectory "bin") -Recurse -Force
    foreach ($requiredFile in @("ffmpeg.exe", "ffprobe.exe")) {
        if (-not (Test-Path -LiteralPath (Join-Path $runtimeDirectory "bin\$requiredFile"))) {
            throw "The FFmpeg runtime could not be copied into the packaging directory ($requiredFile is missing)."
        }
    }
    Remove-Item -LiteralPath (Join-Path $runtimeDirectory "bin\ffplay.exe") -Force -ErrorAction SilentlyContinue
    Write-Output "FFmpeg runtime verified and prepared for packaging ($actualHash)."
}
finally {
    if (Test-Path -LiteralPath $stagingDirectory) {
        Remove-Item -LiteralPath $stagingDirectory -Recurse -Force
    }
}
