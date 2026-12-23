$ErrorActionPreference = "Stop"

# Builds tools\clipfarm-audio.exe from desktop\audio\clipfarm-audio.cpp with MinGW-w64.
$projectRoot = Split-Path -Parent $PSScriptRoot
$sourceFile = Join-Path $projectRoot "desktop/audio/clipfarm-audio.cpp"
$outputFile = Join-Path $PSScriptRoot "clipfarm-audio.exe"

$compiler = (Get-Command "g++" -ErrorAction SilentlyContinue | Select-Object -First 1).Source
if (-not $compiler) {
    $compiler = @("C:\mingw64\bin\g++.exe", "C:\msys64\ucrt64\bin\g++.exe", "C:\msys64\mingw64\bin\g++.exe") |
        Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
}
if (-not $compiler) { throw "MinGW-w64 (g++) wurde nicht gefunden. Installiere es, um die Windows-Audioaufnahme zu bauen." }

& $compiler -std=c++17 -O2 -D_WIN32_WINNT=0x0A00 -static -s -o $outputFile $sourceFile -lole32 -lws2_32 -luuid
if ($LASTEXITCODE -ne 0) { throw "Kompilierung der Audioaufnahme fehlgeschlagen (Exitcode $LASTEXITCODE)." }

Write-Output "Audioaufnahme erstellt: $outputFile"
